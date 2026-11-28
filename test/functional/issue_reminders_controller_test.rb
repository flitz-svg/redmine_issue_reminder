require File.expand_path('../../test_helper', __FILE__)

class IssueRemindersControllerTest < Redmine::ControllerTest
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)

  def setup
    with_reminder_settings
    enable_reminders
    ActionMailer::Base.deliveries.clear
    clear_activity_log
  end

  def test_manual_reminder_is_logged
    @request.session[:user_id] = 2
    post :send_single, params: { issue_id: 3 }
    assert_match(/\| manual +\| sent +\| to=Dave Lopper <dlopper@somenet.foo> \| by=John Smith \| issues=#3$/, activity_log)
  end

  def test_failed_manual_reminder_is_logged_and_reported
    ActionMailer::MessageDelivery.any_instance.stubs(:deliver_now).raises(StandardError, 'SMTP down')
    @request.session[:user_id] = 2
    post :send_single, params: { issue_id: 3 }
    assert_redirected_to '/issues/3'
    assert_match(/An administrator can find the details/, flash[:error])
    assert_not_includes flash[:error], 'SMTP down', 'no raw server error for non-admins'
    assert_match(/\| manual +\| failed +\| to=Dave Lopper .*\| error=SMTP down$/, activity_log)
  end

  def test_admin_sees_the_delivery_error
    ActionMailer::MessageDelivery.any_instance.stubs(:deliver_now).raises(StandardError, 'SMTP down')
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 3 }
    assert_match(/SMTP down/, flash[:error])
  end

  def test_denied_and_ineligible_attempts_send_and_log_nothing
    Issue.find(3).update_column(:status_id, 5)
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 3 }
    assert_empty ActionMailer::Base.deliveries
    assert_equal '', activity_log
  end

  def test_flash_is_in_the_senders_language
    User.find(3).update_column(:language, 'de')
    User.find(2).update_column(:language, 'en')
    @request.session[:user_id] = 2
    post :send_single, params: { issue_id: 3 }
    assert_equal 'Reminder sent to Dave Lopper (dlopper@somenet.foo).', flash[:notice]
  end

  def test_hidden_email_is_not_shown_to_non_admins
    pref = User.find(3).pref
    pref.hide_mail = true
    pref.save!
    Member.create!(project_id: 1, principal: User.find(4), role_ids: [3])
    Role.find(3).add_permission!(:send_issue_reminders)
    @request.session[:user_id] = 4
    post :send_single, params: { issue_id: 3 }
    assert_equal 'Reminder sent to Dave Lopper.', flash[:notice]
  end

  def test_admin_sees_the_email_even_if_hidden
    pref = User.find(3).pref
    pref.hide_mail = true
    pref.save!
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 3 }
    assert_includes flash[:notice], 'dlopper@somenet.foo'
  end

  def test_bulk_send_ignores_projects_without_the_module
    disable_reminders(1)
    @request.session[:user_id] = 1
    post :send_reminders, params: { issue_ids: ['3'] }
    assert_empty ActionMailer::Base.deliveries
  end

  def test_bulk_flash_counts_only_sent_issues
    Issue.find(3).update_column(:status_id, 5)
    @request.session[:user_id] = 1
    post :send_reminders, params: { issue_ids: ['3', '2'] }
    assert_equal 'Reminders sent to 1 user(s) (1 issues).', flash[:notice]
  end

  def test_admin_panel_lists_only_issues_that_can_be_reminded
    Issue.find(2).update_column(:assigned_to_id, 10) # a group
    @request.session[:user_id] = 1
    get :index
    assert_response :success
    assert_select 'a[href=?]', '/issues/3'
    assert_select 'a[href=?]', '/issues/2', 0
  end

  def test_admin_panel_lists_only_projects_with_the_module
    disable_reminders(2)
    @request.session[:user_id] = 1
    get :index
    assert_response :success
    assert_select 'a[href=?]', '/issues/3'
    assert_select 'a[href=?]', '/issues/4', 0
  end

  def test_author_sends_reminder_to_assignee
    @request.session[:user_id] = 2 # jsmith, author of issue 3
    post :send_single, params: { issue_id: 3 }
    assert_redirected_to '/issues/3'
    assert_equal 1, ActionMailer::Base.deliveries.size
    assert_equal ['dlopper@somenet.foo'], ActionMailer::Base.deliveries.last.to
    assert_equal '[Reminder] John Smith asks you to look at 1 issue(s)', ActionMailer::Base.deliveries.last.subject
  end

  def test_user_without_permission_is_denied
    Member.create!(project_id: 1, principal: User.find(4), role_ids: [3])
    @request.session[:user_id] = 4
    post :send_single, params: { issue_id: 3 }
    assert_response :forbidden
    assert_empty ActionMailer::Base.deliveries
  end

  def test_role_with_permission_may_send
    Member.create!(project_id: 1, principal: User.find(4), role_ids: [3])
    Role.find(3).add_permission!(:send_issue_reminders)
    @request.session[:user_id] = 4
    post :send_single, params: { issue_id: 3 }
    assert_redirected_to '/issues/3'
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  def test_closed_issue_cannot_be_reminded_even_by_admin_assignee
    issue = Issue.find(3)
    issue.update_columns(status_id: 5, assigned_to_id: 1) # closed, assigned to the admin himself
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 3 }
    assert_redirected_to '/issues/3'
    assert_empty ActionMailer::Base.deliveries
    assert_match(/No reminder possible/, flash[:error])
  end

  def test_issue_in_project_without_the_module_cannot_be_reminded
    disable_reminders(1)
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 3 }
    assert_redirected_to '/issues/3'
    assert_empty ActionMailer::Base.deliveries
  end

  def test_anonymous_is_sent_to_login
    post :send_single, params: { issue_id: 3 }
    assert_response :redirect
    assert_match %r{/login}, response.location
    assert_empty ActionMailer::Base.deliveries
  end

  def test_unknown_issue_is_404
    @request.session[:user_id] = 1
    post :send_single, params: { issue_id: 999_999 }
    assert_response :not_found
  end

  def test_bulk_send_ignores_closed_issues
    Issue.find(3).update_column(:status_id, 5)
    @request.session[:user_id] = 1
    post :send_reminders, params: { issue_ids: ['3', '2'] } # 3 closed, 2 open (both dlopper)
    assert_redirected_to '/admin/issue_reminders'
    assert_equal 1, ActionMailer::Base.deliveries.size
    assert_match(/\| bulk +\| sent +\| to=Dave Lopper .*\| by=Redmine Admin \| issues=#2$/, activity_log)
    body = ActionMailer::Base.deliveries.last.body.encoded
    assert_includes body, '/issues/2'
    assert_not_includes body, '/issues/3"'
  end

  def test_bulk_send_requires_admin
    @request.session[:user_id] = 2
    post :send_reminders, params: { issue_ids: ['3'] }
    assert_response :forbidden
    assert_empty ActionMailer::Base.deliveries
  end
end

# The "Send reminder" button rendered on the issue page by the hook
class IssueReminderButtonTest < Redmine::ControllerTest
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)
  tests IssuesController

  def setup
    with_reminder_settings
    enable_reminders
  end

  def button_shown?
    response.body.include?('ir-hidden-form')
  end

  def test_button_shown_to_author
    @request.session[:user_id] = 2
    get :show, params: { id: 3 }
    assert_response :success
    assert button_shown?
  end

  def test_button_hidden_from_member_without_permission
    Member.create!(project_id: 1, principal: User.find(4), role_ids: [3])
    @request.session[:user_id] = 4
    get :show, params: { id: 3 }
    assert_response :success
    assert_not button_shown?
  end

  def test_button_hidden_on_closed_issue
    Issue.find(3).update_column(:status_id, 5)
    @request.session[:user_id] = 1
    get :show, params: { id: 3 }
    assert_response :success
    assert_not button_shown?
  end

  def test_button_hidden_in_project_without_the_module
    disable_reminders(1)
    @request.session[:user_id] = 1
    get :show, params: { id: 3 }
    assert_response :success
    assert_not button_shown?
  end

  def test_button_hidden_outside_the_projects_trackers
    with_reminder_settings('project_rules' => { '1' => { 'tracker_ids' => ['2'] } })
    @request.session[:user_id] = 1
    get :show, params: { id: 3 } # Bug
    assert_response :success
    assert_not button_shown?
  end
end

# The plugin settings page (Administration -> Plugins -> Configure)
class IssueReminderSettingsPageTest < Redmine::ControllerTest
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)
  tests SettingsController

  def test_settings_page_shows_enabled_projects_and_their_rules
    enable_reminders(1)
    with_reminder_settings('project_rules' => { '1' => { 'days' => '3', 'tracker_ids' => ['1'] } })
    @request.session[:user_id] = 1
    get :plugin, params: { id: 'redmine_issue_reminder' }
    assert_response :success
    assert_select 'input[name=?][value=?]', 'settings[project_rules][1][days]', '3'
    assert_select 'input[name=?][value=?][checked=checked]', 'settings[project_rules][1][tracker_ids][]', '1'
    assert_select 'input[name=?]', 'settings[project_rules][2][days]', 0
  end

  def test_warning_when_automatic_reminders_are_on_without_projects
    with_reminder_settings('auto_enabled' => '1')
    @request.session[:user_id] = 1
    get :plugin, params: { id: 'redmine_issue_reminder' }
    assert_select '#ir-no-projects-warning'
  end

  def test_rules_of_projects_without_the_module_are_kept_on_save
    enable_reminders(1)
    with_reminder_settings('project_rules' => { '2' => { 'days' => '5', 'tracker_ids' => ['1'] } })
    @request.session[:user_id] = 1
    get :plugin, params: { id: 'redmine_issue_reminder' }
    assert_select 'input[type=hidden][name=?][value=?]', 'settings[project_rules][2][days]', '5'
    assert_select 'input[type=hidden][name=?][value=?]', 'settings[project_rules][2][tracker_ids][]', '1'
  end

  def test_rules_of_deleted_projects_are_dropped
    enable_reminders(1)
    with_reminder_settings('project_rules' => { '999' => { 'days' => '5' } })
    @request.session[:user_id] = 1
    get :plugin, params: { id: 'redmine_issue_reminder' }
    assert_select 'input[name=?]', 'settings[project_rules][999][days]', 0
  end

  def test_saving_project_rules
    enable_reminders(1)
    @request.session[:user_id] = 1
    post :plugin, params: { id: 'redmine_issue_reminder',
                            settings: { 'auto_days' => '14',
                                        'project_rules' => { '1' => { 'days' => '5', 'tracker_ids' => ['1', '2'] } } } }
    assert_response :redirect
    rule = RedmineIssueReminder::Selection.rule_for(Project.find(1), RedmineIssueReminder::Selection.settings)
    assert_equal 5, rule[:days]
    assert_equal [1, 2], rule[:tracker_ids]
  end
end
