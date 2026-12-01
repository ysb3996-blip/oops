module Oops
  # The logs of every tab in the sessions directory (this one, other open tabs
  # and closed tabs whose logs are still kept), read as one history ordered by
  # the time each command ended. Used by --all-tabs.
  #
  # Each log is asked for its own newest count matches and the results are
  # sorted, rather than streaming all logs at once: that keeps one file open at
  # a time however many logs there are, and still reads only count records per
  # log unless the filter is rare.
  class AllTabs
    def initialize(dir)
      @dir = dir
    end

    # Same contract as SessionLog#last: the newest count finished, non-oops
    # records (only failed ones with failed_only, only those containing the
    # text with containing), oldest first. Commands that ended at the same
    # time are ordered by log name, then by their place in the log.
    def last(count, failed_only: false, containing: nil)
      found = logs.flat_map do |name|
        SessionLog.new(File.join(@dir, name))
                  .last(count, failed_only: failed_only, containing: containing)
                  .map { |record| [record, name] }
      rescue SystemCallError
        []
      end
      found.sort_by { |record, name| [record.ended_at.to_i, name, record.seq.to_i] }
           .last(count).map(&:first)
    end

    private

    def logs
      SessionLog.list(@dir).map { |log| log[:name] }
    rescue SystemCallError
      []
    end
  end
end
