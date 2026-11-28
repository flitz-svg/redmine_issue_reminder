module RedmineIssueReminder
  # Which issues get reminders, under which rules, and who receives summaries.
  #
  # A project takes part when its project module "Issue reminders" is enabled.
  # Each project's rule (days without activity, trackers, excluded statuses)
  # comes from the plugin settings: the global defaults, optionally overridden
  # per project in "project_rules". Included statuses are global.
  #
  # An issue qualifies for the automatic run when it is open, assigned to an
  # active user with an email address, matches its project's rule, and has had
  # no activity (issues.updated_on: comment, status, assignee or any field
  # change) for the rule's number of days.
  module Selection
    MODULE = :issue_reminders

    module_function

    def settings
      (Setting.plugin_redmine_issue_reminder rescue nil) || {}
    end

    # Integer ids from a settings list; tolerates nil, strings and hash-shaped values
    def ids(hash, key)
      value = hash.respond_to?(:[]) ? hash[key] : nil
      value = value.values if value.respond_to?(:values)
      Array(value).map { |v| v.to_s.to_i }.reject(&:zero?)
    end

    # Global default for days without activity
    def days(settings)
      [(settings['auto_days'] || '1').to_i, 1].max
    end

    # Active projects with the "Issue reminders" module enabled
    def projects
      Project.active.has_module(MODULE).sorted.to_a
    end

    def enabled_for?(project)
      !!(project&.active? && project.module_enabled?(MODULE))
    end

    # Effective rule of a project: its overrides, otherwise the global defaults.
    def rule_for(project, settings)
      override     = (settings['project_rules'] || {})[project.id.to_s] || {}
      days         = override['days'].to_s.strip
      tracker_ids  = ids(override, 'tracker_ids')
      excluded_ids = ids(override, 'excluded_status_ids')
      {
        days:         days.match?(/\A\d+\z/) && days.to_i >= 1 ? days.to_i : days(settings),
        tracker_ids:  tracker_ids.any? ? tracker_ids : ids(settings, 'auto_tracker_ids'),
        status_ids:   ids(settings, 'auto_status_ids'),
        excluded_ids: excluded_ids.any? ? excluded_ids : ids(settings, 'auto_excluded_status_ids')
      }
    end

    # Whether reminders are possible for this issue at all - the automatic rule
    # without the "days without activity" condition. Used by the per-issue button.
    def eligible?(issue, settings = self.settings)
      return false if issue.nil? || issue.closed?
      return false unless enabled_for?(issue.project)

      user = issue.assigned_to
      return false unless user.is_a?(User) && user.active? && user.mail.present?

      rule = rule_for(issue.project, settings)
      (rule[:tracker_ids].empty? || rule[:tracker_ids].include?(issue.tracker_id)) &&
        (rule[:status_ids].empty? || rule[:status_ids].include?(issue.status_id)) &&
        !rule[:excluded_ids].include?(issue.status_id)
    end

    # Issues due for a reminder, across all enabled projects (each with its rule)
    def stale_issues(settings, now = Time.now)
      projects.flat_map do |project|
        rule  = rule_for(project, settings)
        scope = Issue.open
                     .where(project_id: project.id)
                     .where.not(assigned_to_id: nil)
                     .where('issues.updated_on <= ?', now - rule[:days].days)
                     .includes(:assigned_to, :status, :project, :tracker)
        scope = scope.where(tracker_id: rule[:tracker_ids])     if rule[:tracker_ids].any?
        scope = scope.where(status_id: rule[:status_ids])       if rule[:status_ids].any?
        scope = scope.where.not(status_id: rule[:excluded_ids]) if rule[:excluded_ids].any?
        scope.order(:id).to_a
      end
    end

    # { user => [issues] } - one entry (and so one email) per assignee.
    # Issues assigned to groups or to users without an email address are skipped.
    def by_assignee(issues)
      result = Hash.new { |h, k| h[k] = [] }
      issues.each do |issue|
        user = issue.assigned_to
        next unless user.is_a?(User) && user.active? && user.mail.present?

        result[user] << issue
      end
      result
    end

    # { user => [project ids] } - who receives a summary, and for which projects:
    # - per project, the users whose role there has :receive_issue_reminder_summary
    #   (checked on the roles themselves, so administrators are NOT included
    #   automatically; group members are resolved);
    # - the overview users (summary_user_ids), who get all enabled projects.
    def summary_recipients(settings)
      result = Hash.new { |h, k| h[k] = [] }
      enabled = projects
      enabled.each do |project|
        Member.where(project_id: project.id).includes(:roles, :principal).each do |member|
          next unless member.roles.any? { |role| role.has_permission?(:receive_issue_reminder_summary) }

          principal = member.principal
          users = principal.is_a?(Group) ? principal.users.to_a : [principal]
          users.each { |user| result[user] |= [project.id] }
        end
      end
      all_ids = enabled.map(&:id)
      User.where(id: ids(settings, 'summary_user_ids')).each { |user| result[user] |= all_ids }
      result.select { |user, project_ids| user.is_a?(User) && user.active? && user.mail.present? && project_ids.any? }
    end

    # Description of each enabled project's rule (for logs and the summary email)
    def criteria(settings)
      statuses = IssueStatus.where(id: ids(settings, 'auto_status_ids')).sorted.map(&:name)
      projects.map do |project|
        rule = rule_for(project, settings)
        {
          project_id: project.id,
          project:    project.name,
          days:       rule[:days],
          trackers:   Tracker.where(id: rule[:tracker_ids]).sorted.map(&:name),
          statuses:   statuses,
          excluded:   IssueStatus.where(id: rule[:excluded_ids]).sorted.map(&:name)
        }
      end
    end
  end
end
