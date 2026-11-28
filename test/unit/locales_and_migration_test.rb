require File.expand_path('../../test_helper', __FILE__)
require File.expand_path('../../../db/migrate/001_enable_issue_reminders_module_for_existing_projects', __FILE__)

class IssueReminderLocalesAndMigrationTest < ActiveSupport::TestCase
  include IssueReminderTestHelper
  fixtures(*IssueReminderTestHelper::FIXTURES)

  LOCALES = File.expand_path('../../../config/locales', __FILE__)

  def flat_keys(hash, prefix = nil)
    hash.flat_map do |key, value|
      name = [prefix, key].compact.join('.')
      value.is_a?(Hash) ? flat_keys(value, name) : [name]
    end
  end

  def test_all_locales_have_the_same_keys
    keys = %w[en de es].to_h do |lang|
      [lang, flat_keys(YAML.load_file(File.join(LOCALES, "#{lang}.yml"))[lang]).sort]
    end
    assert_equal keys['en'], keys['de'], 'de.yml differs from en.yml'
    assert_equal keys['en'], keys['es'], 'es.yml differs from en.yml'
  end

  def stored_settings
    Setting.find_by(name: 'plugin_redmine_issue_reminder')&.value
  end

  def migrate_up
    EnableIssueRemindersModuleForExistingProjects.new.up
  end

  def enabled?(project_id)
    Project.find(project_id).module_enabled?(:issue_reminders).present?
  end

  def test_upgrade_enables_the_module_in_the_old_selected_projects
    Setting.plugin_redmine_issue_reminder = reminder_settings.merge('auto_project_ids' => ['1'])
    migrate_up
    assert enabled?(1)
    assert_not enabled?(2)
    assert_not stored_settings.key?('auto_project_ids')
  end

  def test_upgrade_with_empty_project_list_enables_all_active_projects
    Setting.plugin_redmine_issue_reminder = reminder_settings.merge('auto_project_ids' => [])
    migrate_up
    assert Project.active.all? { |p| p.module_enabled?(:issue_reminders) }
  end

  def test_no_old_setting_no_change
    Setting.plugin_redmine_issue_reminder = reminder_settings
    migrate_up
    assert_not enabled?(1)
    assert_not enabled?(2)
  end

  # The 1.2.x form stored no project key at all when no project was ticked
  def test_upgrade_from_old_form_without_project_key_enables_all_active_projects
    Setting.plugin_redmine_issue_reminder = { 'auto_enabled' => '1', 'auto_days' => '7', 'auto_status_ids' => [] }
    migrate_up
    assert Project.active.all? { |p| p.module_enabled?(:issue_reminders) }
    assert_equal '1', stored_settings['summary_send_when_empty'], 'marks the settings as migrated'
    assert_equal '7', stored_settings['auto_days'], 'keeps the other settings'
  end

  def test_upgrade_does_not_enable_everything_when_the_module_is_already_used
    Project.find(1).enable_module!(:issue_reminders)
    Setting.plugin_redmine_issue_reminder = reminder_settings.merge('auto_project_ids' => [])
    migrate_up
    assert enabled?(1)
    assert_not enabled?(2)
    assert_not stored_settings.key?('auto_project_ids')
  end

  def test_running_the_migration_twice_changes_nothing_the_second_time
    Setting.plugin_redmine_issue_reminder = { 'auto_enabled' => '1' }
    migrate_up
    Project.find(2).disable_module!(:issue_reminders)
    migrate_up
    assert_not enabled?(2)
  end
end
