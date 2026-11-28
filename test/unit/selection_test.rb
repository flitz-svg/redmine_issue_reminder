require File.expand_path('../../test_helper', __FILE__)

class RedmineIssueReminderSelectionTest < ActiveSupport::TestCase
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)

  Selection = RedmineIssueReminder::Selection

  def setup
    enable_reminders
  end

  # --- eligibility ------------------------------------------------------------

  def test_open_assigned_issue_is_eligible_with_default_settings
    assert Selection.eligible?(Issue.find(3), reminder_settings)
  end

  def test_project_without_the_module_is_not_eligible
    disable_reminders(1)
    assert_not Selection.eligible?(Issue.find(3), reminder_settings)
  end

  def test_closed_issue_is_not_eligible
    issue = Issue.find(3)
    issue.update_column(:status_id, 5) # Closed
    assert_not Selection.eligible?(issue.reload, reminder_settings)
  end

  def test_issue_without_assignee_is_not_eligible
    assert_not Selection.eligible?(Issue.find(1), reminder_settings)
  end

  def test_issue_assigned_to_locked_user_is_not_eligible
    issue = Issue.find(3)
    issue.update_column(:assigned_to_id, 5) # dlopper2, locked
    assert_not Selection.eligible?(issue.reload, reminder_settings)
  end

  def test_default_tracker_scope
    assert_not Selection.eligible?(Issue.find(3), reminder_settings('auto_tracker_ids' => ['2']))
    assert Selection.eligible?(Issue.find(2), reminder_settings('auto_tracker_ids' => ['2']))
  end

  def test_included_and_excluded_statuses
    issue = Issue.find(3) # New (1)
    assert_not Selection.eligible?(issue, reminder_settings('auto_status_ids' => ['2']))
    assert_not Selection.eligible?(issue, reminder_settings('auto_excluded_status_ids' => ['1']))
    assert Selection.eligible?(issue, reminder_settings('auto_excluded_status_ids' => ['2']))
  end

  # --- per-project rules ------------------------------------------------------

  def test_project_rule_overrides_defaults
    settings = reminder_settings('auto_tracker_ids' => ['2'],
                                 'project_rules' => { '1' => { 'days' => '3', 'tracker_ids' => ['1'],
                                                               'excluded_status_ids' => ['2'] } })
    rule = Selection.rule_for(Project.find(1), settings)
    assert_equal 3, rule[:days]
    assert_equal [1], rule[:tracker_ids]
    assert_equal [2], rule[:excluded_ids]
    assert Selection.eligible?(Issue.find(3), settings), 'Bug allowed by the project rule'
    assert_not Selection.eligible?(Issue.find(2), settings), 'Feature request not in the project rule'
  end

  def test_empty_project_rule_falls_back_to_defaults
    settings = reminder_settings('auto_days' => '9',
                                 'project_rules' => { '1' => { 'days' => '', 'tracker_ids' => [] } })
    rule = Selection.rule_for(Project.find(1), settings)
    assert_equal 9, rule[:days]
    assert_equal [], rule[:tracker_ids]
  end

  def test_invalid_days_fall_back_to_default
    settings = reminder_settings('project_rules' => { '1' => { 'days' => '0' } })
    assert_equal 14, Selection.rule_for(Project.find(1), settings)[:days]
  end

  # --- automatic selection ----------------------------------------------------

  def test_stale_issues_respect_days_and_module
    make_stale(3, 2, 4)
    ids = Selection.stale_issues(reminder_settings).map(&:id)
    assert_includes ids, 3
    assert_includes ids, 2
    assert_includes ids, 4
    assert_not_includes ids, 1, 'unassigned issues are never reminded'

    disable_reminders(2)
    assert_not_includes Selection.stale_issues(reminder_settings).map(&:id), 4

    assert_empty Selection.stale_issues(reminder_settings('auto_days' => '30')).map(&:id) & [2, 3]
  end

  def test_stale_issues_use_each_projects_days
    make_stale(3, 4, days: 5) # 5 days idle
    settings = reminder_settings('project_rules' => { '1' => { 'days' => '3' } }) # project 2: default 14
    ids = Selection.stale_issues(settings).map(&:id)
    assert_includes ids, 3
    assert_not_includes ids, 4
  end

  def test_stale_issues_skip_closed_issues
    make_stale(3)
    Issue.find(3).update_column(:status_id, 5)
    assert_not_includes Selection.stale_issues(reminder_settings).map(&:id), 3
  end

  def test_one_entry_per_assignee
    make_stale(2, 3) # both assigned to dlopper (3)
    by_user = Selection.by_assignee(Selection.stale_issues(reminder_settings))
    assert_equal [2, 3], by_user[User.find(3)].map(&:id).sort
    assert_equal 1, by_user.keys.count { |u| u.id == 3 }
  end

  # --- summary recipients -----------------------------------------------------

  def test_summary_recipients_per_project_from_role_permission
    Role.find(1).add_permission!(:receive_issue_reminder_summary) # Manager: jsmith in project 1
    recipients = Selection.summary_recipients(reminder_settings).transform_keys(&:login)
    assert_equal({ 'jsmith' => [1] }, recipients)
  end

  def test_summary_recipients_need_the_module
    Role.find(1).add_permission!(:receive_issue_reminder_summary)
    disable_reminders(1)
    assert_empty Selection.summary_recipients(reminder_settings)
  end

  def test_administrators_are_not_summary_recipients_automatically
    Role.find(1).add_permission!(:receive_issue_reminder_summary)
    assert_not_includes Selection.summary_recipients(reminder_settings).keys.map(&:login), 'admin'
  end

  def test_overview_users_get_all_enabled_projects
    recipients = Selection.summary_recipients(reminder_settings('summary_user_ids' => ['1', '5']))
                          .transform_keys(&:login)
    assert_equal [1, 2], recipients['admin'].sort
    assert_not recipients.key?('dlopper2'), 'locked users never receive summaries'
  end

  def test_group_members_receive_the_summary
    group = Group.create!(lastname: 'Reviewers')
    group.users << User.find(4) # rhill
    Member.create!(project_id: 2, principal: group, role_ids: [3]) # Reporter
    Role.find(3).add_permission!(:receive_issue_reminder_summary)
    recipients = Selection.summary_recipients(reminder_settings).transform_keys(&:login)
    assert_equal [2], recipients['rhill']
  end
end
