require File.expand_path('../issue_show_hook', __FILE__)

Redmine::Plugin.register :redmine_issue_reminder do
  name 'Redmine Issue Reminder'
  author 'Custom'
  description 'Sends email reminders to users with assigned open issues'
  version '1.3.0'
  requires_redmine version_or_higher: '5.0.0'

  settings default: {
    'auto_enabled'        => '0',
    'auto_interval_hours' => '0', # 0 = cada ejecución del cron envía (comportamiento < 1.2)
    'auto_start_hour'     => '8',
    # Defaults for all projects that have the "Issue reminders" module enabled;
    # each project can override days, trackers and excluded statuses (project_rules).
    'auto_days'           => '1',
    'auto_status_ids'     => [],
    'auto_tracker_ids'    => [],
    'auto_excluded_status_ids' => [],
    'project_rules'       => {},  # { "<project id>" => { "days", "tracker_ids", "excluded_status_ids" } }
    'summary_user_ids'    => [],  # overview recipients: combined summary of all projects
    'summary_send_when_empty' => '1'
  }, partial: 'settings/redmine_issue_reminder'

  # A project takes part when this module is enabled (Project -> Settings -> Modules).
  project_module :issue_reminders do
    # Per-issue "Send reminder" button (admins, author and assignee may always use it)
    permission :send_issue_reminders, { issue_reminders: [:send_single] }, require: :loggedin
    # Receive the summary after automatic runs, for the projects where the role has it
    # (evaluated on project members only)
    permission :receive_issue_reminder_summary, {}, require: :member
  end

  menu :admin_menu,
       :issue_reminder,
       { controller: 'issue_reminders', action: 'index' },
       caption: Proc.new { I18n.t(:ir_menu_caption) },
       html: { class: 'icon icon-email' }
end
