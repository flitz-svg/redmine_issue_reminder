# Load the Redmine helper
require File.expand_path('../../../../test/test_helper', __FILE__)

module IssueReminderTestHelper
  FIXTURES = %i[
    projects users email_addresses user_preferences roles members member_roles
    issues issue_statuses trackers projects_trackers enabled_modules enumerations
    journals journal_details workflows issue_categories versions watchers
    custom_fields custom_values custom_fields_projects custom_fields_trackers
    attachments groups_users
  ].freeze

  # Fixture facts used throughout:
  #   project 1 eCookbook (public), project 2 OnlineStore (private)
  #   jsmith (2): Manager (role 1) in project 1, Developer (role 2) in project 2
  #   dlopper (3): Developer in project 1; rhill (4): no membership; dlopper2 (5): locked
  #   issue 3: project 1, Bug, New, author jsmith, assignee dlopper
  #   issue 2: project 1, Feature request, Assigned, assignee dlopper
  #   issue 4: project 2, Bug, New, author and assignee jsmith

  def reminder_settings(overrides = {})
    {
      'auto_enabled' => '0', 'auto_interval_hours' => '0', 'auto_start_hour' => '8',
      'auto_days' => '14', 'auto_tracker_ids' => [], 'auto_status_ids' => [],
      'auto_excluded_status_ids' => [], 'project_rules' => {},
      'summary_user_ids' => [], 'summary_send_when_empty' => '1'
    }.merge(overrides)
  end

  def with_reminder_settings(overrides = {})
    Setting.plugin_redmine_issue_reminder = reminder_settings(overrides)
  end

  # Enable the "Issue reminders" project module (default: projects 1 and 2)
  def enable_reminders(*project_ids)
    project_ids = [1, 2] if project_ids.empty?
    Project.where(id: project_ids).each { |p| p.enable_module!(:issue_reminders) }
  end

  def disable_reminders(project_id)
    Project.find(project_id).disable_module!(:issue_reminders)
  end

  def clear_activity_log
    File.write(RedmineIssueReminder::ActivityLog.path, '')
  end

  def activity_log
    File.read(RedmineIssueReminder::ActivityLog.path)
  end

  # Every fixture issue is recent, except the given ones (default: 20 days old)
  def make_stale(*issue_ids, days: 20)
    Issue.update_all(updated_on: Time.now)
    Issue.where(id: issue_ids).update_all(updated_on: days.days.ago)
  end
end
