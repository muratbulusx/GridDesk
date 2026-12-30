import Darwin
import Foundation

/// A detached shell that cleans up after this process however it ends, including `kill -9` and crashes.
///
/// The script's standard input is a pipe whose other end we hold open. The kernel closes it when we die, so a
/// script that starts with `read` sleeps the whole time instead of checking every few seconds.
enum Watchdog {
    /// - Returns: our end of the pipe, or nil if the shell couldn't be started. Keep it open; write a line to it
    ///   to tell the script that it isn't needed any more.
    static func spawn(_ script: String) -> Int32? {
        var pipeEnds: [Int32] = [-1, -1]
        guard pipe(&pipeEnds) == 0 else {
            NSLog("GridDesk: failed to create a watchdog pipe: %s", strerror(errno))
            return nil
        }
        let (readEnd, writeEnd) = (pipeEnds[0], pipeEnds[1])
        // No child process may inherit our end, or it would keep the watchdog waiting after we are gone.
        _ = fcntl(readEnd, F_SETFD, FD_CLOEXEC)
        _ = fcntl(writeEnd, F_SETFD, FD_CLOEXEC)
        // Writing to a watchdog that is already gone must be an error, not a signal that ends the app.
        _ = fcntl(writeEnd, F_SETNOSIGPIPE, 1)
        defer { close(readEnd) }

        var attributes: posix_spawnattr_t?
        var fileActions: posix_spawn_file_actions_t?
        guard posix_spawnattr_init(&attributes) == 0, posix_spawn_file_actions_init(&fileActions) == 0 else {
            close(writeEnd)
            return nil
        }
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&fileActions)
        }
        // A session of its own, so that launchd doesn't end it with our process group, and no inherited files
        // except the ones set up below.
        posix_spawnattr_setflags(&attributes, Int16(Int32(POSIX_SPAWN_SETSID) | Int32(POSIX_SPAWN_CLOEXEC_DEFAULT)))
        posix_spawn_file_actions_adddup2(&fileActions, readEnd, 0)
        posix_spawn_file_actions_addopen(&fileActions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, 2, "/dev/null", O_WRONLY, 0)

        func cStrings(_ strings: [String]) -> [UnsafeMutablePointer<CChar>?] { strings.map { strdup($0) } + [nil] }
        var argv = cStrings(["/bin/sh", "-c", script])
        var envp = cStrings(["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=\(NSHomeDirectory())"])
        defer { (argv + envp).forEach { free($0) } }

        var child: pid_t = 0
        let status = posix_spawn(&child, "/bin/sh", &fileActions, &attributes, &argv, &envp)
        guard status == 0 else {
            NSLog("GridDesk: failed to start a watchdog: %s", strerror(status))
            close(writeEnd)
            return nil
        }
        NSLog("GridDesk: watchdog started (pid %d)", child)
        return writeEnd
    }

    /// Lets the script end without doing anything.
    static func dismiss(_ handle: Int32) {
        _ = write(handle, "done\n", 5)
        close(handle)
    }
}
