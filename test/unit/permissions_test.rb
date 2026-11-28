require File.expand_path('../../test_helper', __FILE__)

class RedmineIssueReminderPermissionsTest < ActiveSupport::TestCase
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)

  Permissions = RedmineIssueReminder::Permissions

  def setup
    with_reminder_settings
    enable_reminders
    @issue = Issue.find(3) # project 1, author jsmith (2), assignee dlopper (3)
  end

  def test_admin_author_and_assignee_may_send
    assert Permissions.can_send_single?(User.find(1), @issue)
    assert Permissions.can_send_single?(User.find(2), @issue)
    assert Permissions.can_send_single?(User.find(3), @issue)
  end

  def test_other_member_needs_the_permission
    rhill = User.find(4)
    Member.create!(project_id: 1, principal: rhill, role_ids: [3]) # Reporter
    assert_not Permissions.can_send_single?(rhill, @issue)

    Role.find(3).add_permission!(:send_issue_reminders)
    assert Permissions.can_send_single?(rhill.reload, @issue)
  end

  def test_permission_only_counts_where_the_module_is_enabled
    rhill = User.find(4)
    Member.create!(project_id: 1, principal: rhill, role_ids: [3])
    Role.find(3).add_permission!(:send_issue_reminders)
    disable_reminders(1)
    assert_not Permissions.can_send_single?(rhill.reload, @issue.reload)
    assert_not Permissions.can_send_single?(User.find(1), @issue), 'not even an admin'
  end

  def test_permission_does_not_help_on_issues_the_user_cannot_see
    issue = Issue.find(4) # private project 2
    Role.non_member.add_permission!(:send_issue_reminders)
    assert_not issue.visible?(User.find(4))
    assert_not Permissions.can_send_single?(User.find(4), issue)
  end

  def test_nobody_may_send_for_closed_issues
    @issue.update_column(:status_id, 5)
    assert_not Permissions.can_send_single?(User.find(1), @issue.reload), 'not even an admin'
    assert Permissions.allowed?(User.find(1), @issue), 'the user is still allowed in principle'
  end

  def test_nobody_may_send_outside_the_configured_trackers
    settings = reminder_settings('project_rules' => { '1' => { 'tracker_ids' => ['2'] } })
    assert_not Permissions.can_send_single?(User.find(1), @issue, settings)
  end

  def test_anonymous_may_never_send
    assert_not Permissions.can_send_single?(User.anonymous, @issue)
  end
end
