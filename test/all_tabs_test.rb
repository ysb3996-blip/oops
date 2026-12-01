require "test_helper"
require "tmpdir"

class AllTabsTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def rec(seq, ended, cmd: "c#{ended}", exit: 0, out: "o")
    Oops::Record.new(seq: seq, cmd: cmd, cwd: "/", started_at: ended, ended_at: ended, exit: exit,
                     output: out.b, dropped_bytes: 0, fullscreen: false)
  end

  # Writes records to a log whose name sorts by name_stamp.
  def log(name_stamp, *records)
    path = File.join(@dir, "20261201-#{name_stamp}-#{100 + (name_stamp.to_i % 100)}.jsonl")
    session = Oops::SessionLog.new(path)
    records.each { |r| session.append(r) }
    path
  end

  def all_tabs = Oops::AllTabs.new(@dir)

  def test_merges_logs_by_end_time_and_returns_oldest_first
    log("100000", rec(1, 10), rec(2, 30))
    log("110000", rec(1, 20), rec(2, 40))
    assert_equal [30, 40], all_tabs.last(2).map(&:ended_at)
    assert_equal [10, 20, 30, 40], all_tabs.last(9).map(&:ended_at)
  end

  def test_err_and_grep_filter_before_counting
    log("100000", rec(1, 10, exit: 1), rec(2, 30))
    log("110000", rec(1, 20, cmd: "make", exit: 2), rec(2, 40))
    assert_equal [10, 20], all_tabs.last(5, failed_only: true).map(&:ended_at)
    assert_equal ["make"], all_tabs.last(5, containing: "MAKE").map(&:cmd)
  end

  def test_skips_running_and_oops_records
    log("100000", rec(1, 10))
    log("110000", rec(1, 40), rec(2, 45, cmd: "oops err"), rec(3, 50, exit: nil))
    assert_equal [40], all_tabs.last(1).map(&:ended_at)
  end

  def test_same_end_time_orders_by_log_name_then_seq
    log("110000", rec(1, 10, cmd: "b1"))
    log("100000", rec(1, 10, cmd: "a1"), rec(2, 10, cmd: "a2"))
    assert_equal %w[a1 a2 b1], all_tabs.last(3).map(&:cmd)
    assert_equal %w[a2 b1], all_tabs.last(2).map(&:cmd)
  end

  def test_ignores_other_files_and_unreadable_lines
    path = log("100000", rec(1, 10))
    File.open(path, "a") { |f| f.write("not json\n") }
    File.write(File.join(@dir, "notes.txt"), "x")
    File.write("#{path}.trim", rec(1, 99).to_json_line)
    assert_equal [10], all_tabs.last(5).map(&:ended_at)
  end

  def test_missing_directory_gives_nothing
    assert_equal [], Oops::AllTabs.new(File.join(@dir, "nope")).last(1)
  end

  def test_a_log_that_cannot_be_read_is_skipped
    log("100000", rec(1, 10))
    File.chmod(0o000, log("110000", rec(1, 20)))
    assert_equal [10], all_tabs.last(5).map(&:ended_at)
  end
end
