module Oops
  # The numbered list that `oops pick` shows, and what the user types back.
  # Numbers run from 1 (oldest) so the newest command sits next to the prompt.
  module Picker
    class Invalid < StandardError; end

    # Default number of commands listed.
    COUNT = 10
    # Long commands are cut so each entry stays on one terminal line.
    COMMAND_WIDTH = 60
    # East Asian wide and fullwidth characters and emoji take two terminal
    # columns. A character group counts as wide when any character in it is.
    WIDE = Regexp.new("[" \
                      "\u1100-\u115F\u231A\u231B\u2329\u232A\u23E9-\u23EC\u23F0\u23F3\u25FD\u25FE\u2614\u2615" \
                      "\u2648-\u2653\u267F\u2693\u26A1\u26AA\u26AB\u26BD\u26BE\u26C4\u26C5\u26CE\u26D4\u26EA" \
                      "\u26F2\u26F3\u26F5\u26FA\u26FD\u2705\u270A\u270B\u2728\u274C\u274E\u2753-\u2755\u2757" \
                      "\u2795-\u2797\u27B0\u27BF\u2B1B\u2B1C\u2B50\u2B55\u2E80-\u303E\u3041-\u33FF\u3400-\u4DBF" \
                      "\u4E00-\u9FFF\uA000-\uA4CF\uA960-\uA97F\uAC00-\uD7A3\uF900-\uFAFF\uFE0F\uFE10-\uFE19" \
                      "\uFE30-\uFE6F\uFF00-\uFF60\uFFE0-\uFFE6\u{1F004}\u{1F0CF}\u{1F18E}\u{1F191}-\u{1F19A}" \
                      "\u{1F1E6}-\u{1F1FF}\u{1F200}-\u{1F251}\u{1F300}-\u{1F64F}\u{1F680}-\u{1F6FF}" \
                      "\u{1F900}-\u{1F9FF}\u{1FA70}-\u{1FAFF}\u{20000}-\u{3FFFD}]")
    INVISIBLE = /\A[\p{Mn}\p{Me}\p{Cf}]+\z/

    module_function

    # One line per record. formatter cleans and masks the command line the
    # same way the copied text is, so a token never shows up in the list.
    # With tabs (--all-tabs), the commands come from several tabs, so each
    # line also names its directory, and a command from another day than now
    # shows its date.
    def menu(records, formatter, tabs: false, now: Time.now)
      digits = records.size.to_s.size
      rows = records.map do |record|
        result = formatter.format([record])
        parts = details(record, result.lines, now: tabs && now)
        directory = tabs && formatter.directory(record, one_line: true)
        parts << directory if directory && !directory.empty?
        [short(result.command_line), parts.join(", ")]
      end
      width = rows.map { |command, _| columns(command) }.max
      rows.each_with_index.map do |(command, details), i|
        "#{(i + 1).to_s.rjust(digits)}  $ #{command}#{' ' * (width - columns(command))}  (#{details})"
      end
    end

    # Numbers, ranges (2-4) or both, separated by spaces or commas. Returns
    # the chosen positions (1-based), sorted and without repeats, so the copy
    # keeps the order the commands ran in. Raises Invalid otherwise.
    def parse(input, size)
      tokens = input.to_s.split(/[\s,]+/).reject(&:empty?)
      raise Invalid, "nothing picked." if tokens.empty?

      tokens.flat_map { |token| positions(token, size) }.uniq.sort
    end

    def positions(token, size)
      first, last = token.match(/\A(\d+)(?:-(\d+))?\z/)&.captures
      raise Invalid, "not a number: #{token}" unless first

      range = first.to_i..(last || first).to_i
      bad = [range.begin, range.end].find { |n| n < 1 || n > size }
      raise Invalid, "no command numbered #{bad} (1-#{size})" if bad
      raise Invalid, "backwards range: #{token}" if range.none?

      range.to_a
    end

    def short(command)
      first, rest = command.to_s.split("\n", 2)
      first = first.to_s
      first = "#{cut(first, COMMAND_WIDTH - 3)}..." if columns(first) > COMMAND_WIDTH
      rest ? "#{first} ..." : first
    end

    def columns(text)
      text.each_grapheme_cluster.sum { |group| group_columns(group) }
    end

    def cut(text, limit)
      used = 0
      text.each_grapheme_cluster.take_while { |group| (used += group_columns(group)) <= limit }.join
    end

    def group_columns(group)
      return 2 if group.match?(WIDE)

      group.match?(INVISIBLE) ? 0 : 1
    end

    # With now, the time gets a date when it is not on now's day.
    def details(record, lines, now: nil)
      parts = [record.running? ? "running" : "exit #{record.exit}", "#{lines} #{lines == 1 ? 'line' : 'lines'}"]
      return parts unless record.started_at

      started = Time.at(record.started_at.to_i)
      parts << started.strftime(now && [started.year, started.yday] != [now.year, now.yday] ? "%m/%d %H:%M" : "%H:%M")
    end

    private_class_method :positions, :short, :columns, :cut, :group_columns, :details
  end
end
