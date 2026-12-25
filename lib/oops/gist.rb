require "open3"

module Oops
  # Uploads text as a secret gist through the GitHub CLI and returns its URL.
  # oops never talks to GitHub or touches a token itself; gh does both.
  module Gist
    class Error < StandardError; end
    class NotFound < Error; end

    FILENAME = "oops.md".freeze
    # Seconds to wait for gh; it has to reach GitHub, so this is longer than
    # the clipboard timeout.
    TIMEOUT = 30
    # gh --version only reads its own files, so oops doctor can wait less.
    VERSION_TIMEOUT = 5
    # Seconds to wait for the rest of the output after gh has exited.
    DRAIN_TIMEOUT = 1
    NO_GH = "--gist needs the GitHub CLI (gh). Install it from https://cli.github.com " \
            "and run  gh auth login  once.".freeze
    NOT_LOGGED_IN = "gh is not logged in to GitHub. Run  gh auth login  first.".freeze

    module_function

    # Returns the gist URL. Raises Error when gh is missing, not logged in,
    # fails, times out or prints no URL. env supplies PATH for finding gh.
    def create(text, description:, env: ENV, timeout: TIMEOUT)
      argv = ["gh", "gist", "create", "-", "--filename", FILENAME, "--desc", description]
      out, err, status = capture(argv, text, env, timeout)
      raise Error, failure_message(err) unless status.success?

      url = out.lines.map(&:strip).reverse.find { |line| line.start_with?("https://") }
      raise Error, "gh gist create printed no URL" if url.nil?

      url
    end

    # The version from the first line of `gh --version`, or nil when gh fails
    # or prints no version. Raises NotFound when gh is not on PATH.
    def version(env: ENV, timeout: VERSION_TIMEOUT)
      out, _err, status = capture(%w[gh --version], "", env, timeout)
      status.success? ? out.lines.first.to_s[/\d+(?:\.\d+)+/] : nil
    end

    def capture(argv, text, env, timeout)
      spawn_env = env["PATH"] ? { "PATH" => env["PATH"] } : {}
      Open3.popen3(spawn_env, *argv, pgroup: true) do |stdin, stdout, stderr, wait|
        outputs = Array.new(2) { "".b }
        readers = [stdout, stderr].zip(outputs).map { |io, output| Thread.new { drain(io, output) } }
        # In a thread because a text larger than the pipe buffer blocks until
        # gh reads it, which would keep the timeout from starting.
        writer = Thread.new { feed(stdin, text) }
        unless wait.join(timeout)
          kill_group(wait.pid)
          [writer, *readers].each(&:kill)
          raise Error, "gh timed out after #{timeout}s"
        end
        # A process that gh left running can hold the pipes open, so the end
        # of the output may never come.
        deadline = now + DRAIN_TIMEOUT
        readers.each { |reader| reader.join([deadline - now, 0].max) }
        [writer, *readers].each(&:kill).each(&:join)
        [*outputs.map { |output| output.force_encoding(Encoding.default_external) }, wait.value]
      end
    rescue Errno::ENOENT
      raise NotFound, NO_GH
    rescue SystemCallError, IOError => e
      raise Error, "gh: #{e.message}"
    end

    def feed(io, text)
      io.write(text)
      io.close
    rescue SystemCallError, IOError
      nil
    end

    def drain(io, output)
      loop { output << io.readpartial(65_536) }
    rescue SystemCallError, IOError
      nil
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def kill_group(pid)
      Process.kill("KILL", -pid)
    rescue SystemCallError
      nil
    end

    # gh asks for `gh auth login` when it has no usable token. Otherwise the
    # last line of its stderr holds the error; earlier lines are progress.
    def failure_message(err)
      return NOT_LOGGED_IN if err.match?(/gh auth login/)

      last = err.lines.map(&:strip).reject(&:empty?).last
      last ? "gh gist create failed: #{last}" : "gh gist create failed"
    end

    private_class_method :capture, :feed, :drain, :now, :kill_group, :failure_message
  end
end
