import Foundation
import LFKit
import LFTestSupport
import Testing

// Serialized: several tests replace the shared environment.
@Suite("Terminal environment", .serialized)
struct LoginEnvironmentTests {
    /// A stand-in for the user's shell: prints what a real one would, ignoring its arguments.
    private func fakeShell(_ body: String, in sandbox: Sandbox) throws -> String {
        let path = sandbox.path("fake-shell")
        try "#!/bin/sh\n\(body)\n".write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    private static let begin = LoginEnvironment.beginMarker
    private static let end = LoginEnvironment.endMarker

    @Test("only the variables git needs come back, and noise around them is ignored")
    func filters() throws {
        let sandbox = Sandbox()
        let shell = try fakeShell("""
            echo 'Welcome to my fancy prompt'
            printf '%s' '\(Self.begin)'
            printf 'PATH=/opt/homebrew/bin:/usr/bin\\0SSH_AUTH_SOCK=/tmp/agent.sock\\0GITHUB_TOKEN=ghp_example\\0GIT_DIR=/etc\\0GIT_WORK_TREE=/x\\0HOME=/nobody\\0EDITOR=vim\\0https_proxy=http://proxy:3128\\0GCM_CREDENTIAL_STORE=keychain\\0'
            printf '%s' '\(Self.end)'
            echo 'bye'
            """, in: sandbox)

        let captured = LoginEnvironment.forGit(LoginEnvironment.capture(shell: shell, timeout: 10))

        #expect(captured["PATH"] == "/opt/homebrew/bin:/usr/bin")
        #expect(captured["SSH_AUTH_SOCK"] == "/tmp/agent.sock")
        #expect(captured["GITHUB_TOKEN"] == "ghp_example")
        #expect(captured["https_proxy"] == "http://proxy:3128")
        #expect(captured["GCM_CREDENTIAL_STORE"] == "keychain")
        #expect(captured["GIT_DIR"] == nil, "variables that would point git at another repository are never taken")
        #expect(captured["GIT_WORK_TREE"] == nil)
        #expect(captured["HOME"] == nil)
        #expect(captured["EDITOR"] == nil)
    }

    @Test("hooks get everything the shell exports, except what would misdirect git or the shell")
    func forHooks() throws {
        let sandbox = Sandbox()
        let shell = try fakeShell("""
            printf '%s' '\(Self.begin)'
            printf 'JAVA_HOME=/jdk\\0LANG=en_US.UTF-8\\0PATH=/usr/bin\\0GIT_DIR=/etc\\0GIT_WORK_TREE=/x\\0GIT_INDEX_FILE=/i\\0PWD=/somewhere\\0SHLVL=3\\0_=/usr/bin/env\\0'
            printf '%s' '\(Self.end)'
            """, in: sandbox)

        let hooks = LoginEnvironment.forHooks(LoginEnvironment.capture(shell: shell, timeout: 10))

        #expect(hooks == ["JAVA_HOME": "/jdk", "LANG": "en_US.UTF-8", "PATH": "/usr/bin"])
    }

    @Test("a commit hook sees the shell's variables; other git commands do not")
    func commitHookSeesThem() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n", message: "one")
        let hook = fixture.directory.appendingPathComponent(".git/hooks/pre-commit")
        try "#!/bin/sh\necho \"${LFGIT_TEST_HOME:-unset} ${GIT_NAMESPACE:-unset}\" > seen\n"
            .write(to: hook, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        GitEnvironment.shared.set(["LFGIT_TEST_HOME": "/from-zshrc", "GIT_NAMESPACE": "elsewhere"])
        defer { GitEnvironment.shared.set([:]) }
        let client = GitClient(directory: fixture.directory)

        try client.commit(message: "two", amend: true)

        let seen = try String(contentsOf: fixture.directory.appendingPathComponent("seen"), encoding: .utf8)
        #expect(seen == "/from-zshrc unset\n")
        let plain = try fixture.git.run(["-c", "alias.show-env=!echo ${LFGIT_TEST_HOME:-unset}", "show-env"])
        #expect(plain.text == "unset")
    }

    @Test("a real zsh hands over what .zprofile and .zshrc export")
    func realZsh() throws {
        let sandbox = Sandbox()
        try "export LFGIT_FROM_PROFILE=profile\n".write(toFile: sandbox.path(".zprofile"), atomically: true, encoding: .utf8)
        try "export LFGIT_FROM_RC=rc\n".write(toFile: sandbox.path(".zshrc"), atomically: true, encoding: .utf8)
        let shell = try fakeShell("ZDOTDIR='\(sandbox.root.path)' exec /bin/zsh \"$@\"", in: sandbox)

        let hooks = LoginEnvironment.forHooks(LoginEnvironment.capture(shell: shell, timeout: 10))

        #expect(hooks["LFGIT_FROM_PROFILE"] == "profile")
        #expect(hooks["LFGIT_FROM_RC"] == "rc")
    }

    @Test("a value with equals signs and spaces stays whole")
    func values() throws {
        let sandbox = Sandbox()
        let shell = try fakeShell("""
            printf '%s' '\(Self.begin)'
            printf 'GIT_SSH_COMMAND=ssh -o IdentityAgent=/a b/agent -i key=1\\0'
            printf '%s' '\(Self.end)'
            """, in: sandbox)

        #expect(LoginEnvironment.capture(shell: shell, timeout: 10)["GIT_SSH_COMMAND"] == "ssh -o IdentityAgent=/a b/agent -i key=1")
    }

    @Test("a shell that hangs is stopped and gives nothing")
    func timesOut() throws {
        let sandbox = Sandbox()
        let shell = try fakeShell("sleep 30", in: sandbox)
        let started = Date()

        #expect(LoginEnvironment.capture(shell: shell, timeout: 1).isEmpty)
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test("a missing shell, or one that prints no markers, gives nothing")
    func failures() throws {
        let sandbox = Sandbox()
        #expect(LoginEnvironment.capture(shell: "/no/such/shell", timeout: 5).isEmpty)
        #expect(LoginEnvironment.capture(shell: try fakeShell("echo hello", in: sandbox), timeout: 5).isEmpty)
    }

    @Test("git runs with the captured environment, under the app's own settings")
    func gitUsesIt() throws {
        let sandbox = Sandbox()
        GitEnvironment.shared.set(["GH_HOST": "example.test", "GIT_TERMINAL_PROMPT": "1"])
        defer { GitEnvironment.shared.set([:]) }
        let git = Git(directory: sandbox.root)

        let result = try git.run(["-c", "alias.show-env=!echo $GH_HOST $GIT_TERMINAL_PROMPT", "show-env"])

        #expect(result.text == "example.test 0", "the app always keeps git from prompting")
    }

    @Test("a failed login says what to do about it")
    func hint() {
        let error = GitError.failed(arguments: ["fetch"], status: 128,
                                    stderr: "fatal: could not read Username for 'https://git.example.com': terminal prompts disabled")
        #expect(error.description.contains("access token"))
        let other = GitError.failed(arguments: ["status"], status: 1, stderr: "fatal: nope")
        #expect(!other.description.contains("access token"))
    }
}
