module RedmineIssueReminder
  # Collects the outcome of an automatic run and produces the summary data for a
  # recipient - limited to the projects that recipient may see.
  module Report
    module_function

    def new_report(run_at, criteria)
      { run_at: run_at, criteria: criteria, entries: [] }
    end

    # One entry per reminder email (sent, or failed with error)
    def add(report, user, issues, error: nil)
      report[:entries] << {
        name:   user.name,
        mail:   user.mail,
        issues: issues.map { |i| [i.project_id, i.project.name, i.tracker.name] },
        error:  error
      }
    end

    # Data for the summary template. project_ids: the projects the recipient may
    # see (nil = all). Per person, only the issues of those projects are counted.
    #   sent:   [[name, mail, issue count]]
    #   failed: [[name, mail, issue count, error]]
    #   groups: { [project name, tracker name] => { [name, mail] => issue count } }
    def view(report, project_ids = nil)
      visible = ->(project_id) { project_ids.nil? || project_ids.include?(project_id) }
      sent, failed, groups = [], [], {}

      report[:entries].each do |entry|
        issues = entry[:issues].select { |project_id, _, _| visible.call(project_id) }
        next if issues.empty?

        if entry[:error]
          failed << [entry[:name], entry[:mail], issues.size, entry[:error]]
        else
          sent << [entry[:name], entry[:mail], issues.size]
          issues.each do |_, project_name, tracker_name|
            counts = (groups[[project_name, tracker_name]] ||= Hash.new(0))
            counts[[entry[:name], entry[:mail]]] += 1
          end
        end
      end

      {
        run_at:      report[:run_at],
        sent:        sent,
        failed:      failed,
        groups:      groups,
        issue_count: sent.sum { |_name, _mail, count| count },
        criteria:    report[:criteria].select { |c| visible.call(c[:project_id]) }
      }
    end
  end
end
