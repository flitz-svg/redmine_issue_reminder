require 'logger'

module RedmineIssueReminder
  # Audit log of every reminder email: log/issue_reminder_audit.log in the Redmine
  # directory. It is a separate file from the cron output the settings page
  # suggests (log/issue_reminder.log).
  #
  # One line per email, e.g.
  #   2026-01-12 07:00:04 +0000 | automatic | sent     | to=Jane Doe <jane@example.com> | by=- | issues=#12,#15
  #   2026-01-13 10:12:40 +0000 | manual    | sent     | to=Jane Doe <jane@example.com> | by=John Smith | issues=#12
  #   2026-01-12 07:00:05 +0000 | summary   | failed   | to=Team Lead <lead@example.com> | by=- | issues=7 | error=...
  # plus "run" lines at the start and end of each automatic run.
  #
  # The file contains names and email addresses; rotate and retain it according
  # to your privacy rules. The web server and the cron/rake user must both be
  # able to write it (if one cannot, entries go to the Rails log instead).
  module ActivityLog
    module_function

    def path
      Rails.root.join('log', 'issue_reminder_audit.log')
    end

    def reminder(kind, recipient, issues, sender: nil, error: nil)
      write(kind, error ? 'failed' : 'sent',
            "to=#{person(recipient)} | by=#{sender ? clean(sender.name) : '-'} | " \
            "issues=#{Array(issues).map { |i| "##{i.id}" }.join(',')}",
            error)
    end

    def summary(recipient, issue_count, error: nil)
      write('summary', error ? 'failed' : 'sent', "to=#{person(recipient)} | by=- | issues=#{issue_count}", error)
    end

    def run(event, details)
      write('run', event, clean(details))
    end

    def write(kind, status, details, error = nil)
      line = format('%-9s | %-8s | %s', kind, status, details)
      line += " | error=#{clean(error)}" if error
      logger.info(line)
    rescue StandardError => e
      # Logging must never break sending; fall back to the Rails log
      Rails.logger.warn("[IssueReminder] could not write #{path}: #{e.message} (#{line})")
    end

    def person(user)
      "#{clean(user.name)} <#{clean(user.mail)}>"
    end

    # One entry per line, and no field separators inside values
    def clean(value)
      value.to_s.gsub(/\s*[\r\n|]+\s*/, ' ').strip
    end

    def logger
      @logger ||= Logger.new(path.to_s).tap do |l|
        l.formatter = proc { |_severity, time, _prog, msg| "#{time.strftime('%Y-%m-%d %H:%M:%S %z')} | #{msg}\n" }
      end
    end
  end
end
