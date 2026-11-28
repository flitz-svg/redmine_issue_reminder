require File.expand_path('../../test_helper', __FILE__)
require 'rake'

class IssueReminderMailerAndTaskTest < ActiveSupport::TestCase
  include IssueReminderTestHelper
  include Redmine::I18n
  fixtures(*IssueReminderTestHelper::FIXTURES)

  def setup
    ActionMailer::Base.deliveries.clear
    with_reminder_settings
    enable_reminders
    clear_activity_log
  end

  # --- emails ---------------------------------------------------------------

  def test_reminder_in_german
    user = User.find(3)
    user.update_column(:language, 'de')
    mail = IssueReminderMailer.reminder_email(user, [Issue.find(3)]).deliver_now
    assert_match(/\A\[Erinnerung\]/, mail.subject)
    assert_includes mail.subject, 'ohne Aktivit'
    body = mail.body.encoded
    assert_includes body, 'Letzte Aktivit'
    assert_includes body, 'setzt die Erinnerung'
  end

  def test_reminder_falls_back_to_english_for_unknown_language
    user = User.find(3)
    user.update_column(:language, 'it')
    mail = IssueReminderMailer.reminder_email(user, [Issue.find(3)]).deliver_now
    assert_match(/\A\[Reminder\]/, mail.subject)
    assert_not_includes mail.body.encoded, 'translation missing'
  end

  def test_automatic_reminder_explains_why_issues_are_listed
    mail = IssueReminderMailer.reminder_email(User.find(3), [Issue.find(3)], days: 14).deliver_now
    assert_equal '[Reminder] 1 of your issue(s) without activity for 14+ days', mail.subject
    assert_includes mail.body.encoded, 'Reminder: issues without recent activity'
    assert_includes mail.body.encoded, 'no activity for 14 days or more'
  end

  def test_manual_reminder_names_the_sender
    mail = IssueReminderMailer.reminder_email(User.find(3), [Issue.find(3)], sender: User.find(2)).deliver_now
    assert_equal '[Reminder] John Smith asks you to look at 1 issue(s)', mail.subject
    assert_includes mail.body.encoded, 'Reminder from John Smith'
  end

  def test_tracker_column_and_project_only_when_several_projects
    single = IssueReminderMailer.reminder_email(User.find(3), [Issue.find(3)]).deliver_now.body.encoded
    assert_includes single, '>Tracker<'
    assert_includes single, 'Bug'
    assert_not_includes single, 'eCookbook'
    multi = IssueReminderMailer.reminder_email(User.find(2), [Issue.find(3), Issue.find(4)]).deliver_now.body.encoded
    assert_includes multi, 'eCookbook'
    assert_includes multi, 'OnlineStore'
  end

  def test_reminder_shows_last_activity_in_the_recipients_format
    issue = Issue.find(3)
    issue.update_column(:updated_on, Time.utc(2021, 3, 14, 12, 0))
    user = User.find(3)
    mail = IssueReminderMailer.reminder_email(user, [issue.reload]).deliver_now
    assert_includes mail.body.encoded, format_time(issue.updated_on, true, user)
  end

  def test_emails_are_marked_auto_submitted
    reminder = IssueReminderMailer.reminder_email(User.find(3), [Issue.find(3)]).deliver_now
    assert_equal 'auto-generated', reminder.header['Auto-Submitted'].to_s
  end

  def test_user_content_is_html_escaped
    issue = Issue.find(3)
    issue.update_column(:subject, '<script>alert(1)</script> & co')
    body = IssueReminderMailer.reminder_email(User.find(3), [issue.reload]).deliver_now.body.encoded
    assert_not_includes body, '<script>alert(1)</script>'
    assert_includes body, '&lt;script&gt;alert(1)&lt;/script&gt; &amp; co'

    report = { run_at: Time.now, sent: [['<b>Evil</b>', 'x@example.com', 1]], failed: [], issue_count: 1,
               groups: { ['<i>Proj</i>', 'Bug'] => { ['<b>Evil</b>', 'x@example.com'] => 1 } }, criteria: [] }
    summary = IssueReminderMailer.summary_email(User.find(1), report).deliver_now.body.encoded
    assert_not_includes summary, '<b>Evil</b>'
    assert_not_includes summary, '<i>Proj</i>'
  end

  def test_summary_failures_show_no_addresses_or_raw_errors
    report = RedmineIssueReminder::Report.new_report(Time.now, RedmineIssueReminder::Selection.criteria(reminder_settings))
    RedmineIssueReminder::Report.add(report, User.find(3), [Issue.find(3)], error: 'SMTP 550 relay denied')
    body = IssueReminderMailer.summary_email(User.find(2), RedmineIssueReminder::Report.view(report)).deliver_now.body.encoded
    assert_includes body, 'Dave Lopper (1)'
    assert_not_includes body, 'dlopper@somenet.foo'
    assert_not_includes body, 'SMTP 550'
    assert_includes body, 'audit log'
  end

  def test_sending_restores_the_callers_language
    ::I18n.locale = :en
    user = User.find(3)
    user.update_column(:language, 'de')
    IssueReminderMailer.reminder_email(user, [Issue.find(3)]).deliver_now
    assert_equal :en, ::I18n.locale
  end

  def test_summary_lists_recipients_and_counts
    report = { run_at: Time.now, sent: [['Dave Lopper', 'dlopper@somenet.foo', 2]], failed: [],
               issue_count: 2, criteria: RedmineIssueReminder::Selection.criteria(reminder_settings) }
    mail = IssueReminderMailer.summary_email(User.find(2), report).deliver_now
    assert_equal ['jsmith@somenet.foo'], mail.to
    assert_equal '[Reminder summary] 1 people reminded (one email each), 2 issue(s)', mail.subject
    assert_includes mail.body.encoded, 'Dave Lopper'
  end

  def test_summary_is_grouped_by_project_and_tracker
    groups = { ['eCookbook', 'Bug'] => { ['Dave Lopper', 'dlopper@somenet.foo'] => 2 },
               ['eCookbook', 'Feature request'] => { ['Dave Lopper', 'dlopper@somenet.foo'] => 1,
                                                     ['John Smith', 'jsmith@somenet.foo'] => 1 } }
    report = { run_at: Time.now, sent: [['Dave Lopper', 'dlopper@somenet.foo', 3], ['John Smith', 'jsmith@somenet.foo', 1]],
               failed: [], issue_count: 4, groups: groups,
               criteria: RedmineIssueReminder::Selection.criteria(reminder_settings) }
    body = IssueReminderMailer.summary_email(User.find(1), report).deliver_now.body.encoded
    assert_includes body, 'eCookbook › Bug'
    assert_includes body, 'eCookbook › Feature request'
    assert_includes body, '<strong>one email each to 2 people</strong>'
    assert_includes body, '<strong>2 issues</strong> for 2 people'
    assert_includes body, 'only one email'
  end

  # --- rake task -----------------------------------------------------------

  def run_task(env = {})
    Rails.application.load_tasks unless Rake::Task.task_defined?('redmine:issue_reminder:send')
    task = Rake::Task['redmine:issue_reminder:send']
    task.reenable
    old = env.keys.index_with { |k| ENV[k] }
    env.each { |k, v| ENV[k] = v }
    capture_io { task.invoke }.first
  ensure
    old&.each { |k, v| ENV[k] = v }
  end

  def test_task_does_nothing_while_disabled
    make_stale(2, 3)
    out = run_task('FORCE' => '1')
    assert_match(/desactivados/, out)
    assert_empty ActionMailer::Base.deliveries
  end

  def test_task_sends_one_email_per_assignee_and_a_summary
    make_stale(2, 3, 4) # 2 + 3 -> dlopper, 4 -> jsmith
    with_reminder_settings('auto_enabled' => '1', 'summary_user_ids' => ['1'])
    run_task('FORCE' => '1')
    to = ActionMailer::Base.deliveries.map { |m| m.to.first }
    assert_equal 1, to.count('dlopper@somenet.foo'), 'one email per person'
    assert_equal 1, to.count('jsmith@somenet.foo')
    assert_equal 1, to.count('admin@somenet.foo'), 'summary'
    summary = ActionMailer::Base.deliveries.find { |m| m.to == ['admin@somenet.foo'] }
    assert_equal '[Reminder summary] 2 people reminded (one email each), 3 issue(s)', summary.subject
    assert_includes summary.body.encoded, 'eCookbook › Bug'
    assert_includes summary.body.encoded, 'OnlineStore › Bug'

    log = activity_log
    assert_match(/\| run +\| started +\| eCookbook: days=14 trackers=all statuses=all excluded=- ; OnlineStore: days=14 /, log)
    assert_match(/\| automatic \| sent +\| to=Dave Lopper <dlopper@somenet.foo> \| by=- \| issues=#2,#3$/, log)
    assert_match(/\| summary +\| sent +\| to=Redmine Admin <admin@somenet.foo> \| by=- \| issues=3$/, log)
    assert_match(/\| run +\| finished \| reminder emails sent=2 failed=0 issues=3$/, log)
  end

  def test_task_respects_module_and_project_rules
    make_stale(2, 3, 4)
    disable_reminders(2)
    with_reminder_settings('auto_enabled' => '1', 'project_rules' => { '1' => { 'tracker_ids' => ['1'] } })
    run_task('FORCE' => '1')
    # only issue 3 (project 1, Bug) qualifies -> one email to dlopper, no summary configured
    assert_equal [['dlopper@somenet.foo']], ActionMailer::Base.deliveries.map(&:to)
  end

  def test_dry_run_sends_nothing
    make_stale(2, 3)
    with_reminder_settings('summary_user_ids' => ['1'])
    out = run_task('DRY_RUN' => '1')
    assert_match(/simulación/, out)
    assert_match(/resumen -> admin@somenet.foo/, out)
    assert_empty ActionMailer::Base.deliveries
    assert_equal '', activity_log, 'a dry run is not logged as sent'
  end

  def test_summary_sent_when_nothing_was_due
    with_reminder_settings('auto_enabled' => '1', 'summary_user_ids' => ['1'])
    Issue.update_all(updated_on: Time.now) # nothing stale
    run_task('FORCE' => '1')
    assert_equal [['admin@somenet.foo']], ActionMailer::Base.deliveries.map(&:to)
  end

  def test_summary_only_contains_the_recipients_projects
    make_stale(2, 3, 4) # 2 + 3: project 1 (dlopper), 4: project 2 (jsmith)
    Role.find(2).add_permission!(:receive_issue_reminder_summary) # Developer: dlopper in 1, jsmith in 2
    with_reminder_settings('auto_enabled' => '1')
    run_task('FORCE' => '1')
    summaries = ActionMailer::Base.deliveries.select { |m| m.subject.start_with?('[Reminder summary]') }
    by_recipient = summaries.to_h { |m| [m.to.first, m.body.encoded] }

    assert_includes by_recipient['dlopper@somenet.foo'], 'eCookbook › '
    assert_not_includes by_recipient['dlopper@somenet.foo'], 'OnlineStore'
    assert_includes by_recipient['jsmith@somenet.foo'], 'OnlineStore › Bug'
    assert_not_includes by_recipient['jsmith@somenet.foo'], 'eCookbook'
    assert_not by_recipient.key?('admin@somenet.foo'), 'admins are not added automatically'
  end

  def test_reminder_email_uses_the_projects_days
    make_stale(3, days: 5)
    with_reminder_settings('auto_enabled' => '1', 'project_rules' => { '1' => { 'days' => '3' } })
    run_task('FORCE' => '1')
    mail = ActionMailer::Base.deliveries.find { |m| m.to == ['dlopper@somenet.foo'] }
    assert_equal '[Reminder] 1 of your issue(s) without activity for 3+ days', mail.subject
  end

  def test_nothing_happens_without_enabled_projects
    make_stale(2, 3, 4)
    disable_reminders(1)
    disable_reminders(2)
    with_reminder_settings('auto_enabled' => '1', 'summary_user_ids' => ['1'])
    out = run_task('FORCE' => '1')
    assert_match(/ningún proyecto tiene activado el módulo/, out)
    assert_empty ActionMailer::Base.deliveries
    assert_match(/\| run +\| skipped +\| no project has the 'Issue reminders' module enabled$/, activity_log)
  end

  def test_run_line_cannot_be_forged_through_names
    make_stale(3)
    Project.find(1).update_column(:name, "Evil|Name\nfake | line")
    with_reminder_settings('auto_enabled' => '1')
    run_task('FORCE' => '1')
    lines = activity_log.lines
    assert lines.all? { |l| l =~ /\A\d{4}-\d{2}-\d{2} / }, 'every log line starts with a timestamp'
    assert_match(/\| run +\| started +\| Evil Name fake line: days=14/, activity_log)
  end

  def test_failed_delivery_is_reported_in_the_summary_and_log
    make_stale(3)
    with_reminder_settings('auto_enabled' => '1', 'summary_user_ids' => ['1'])
    IssueReminderMailer.stubs(:reminder_email).raises(StandardError, 'SMTP down')
    run_task('FORCE' => '1')
    summary = ActionMailer::Base.deliveries.find { |m| m.to == ['admin@somenet.foo'] }
    assert_includes summary.body.encoded, 'Dave Lopper (1)'
    assert_match(/\| automatic \| failed +\| to=Dave Lopper .*\| error=SMTP down$/, activity_log)
    assert_match(/\| run +\| finished \| reminder emails sent=0 failed=1 issues=0$/, activity_log)
  end

end
