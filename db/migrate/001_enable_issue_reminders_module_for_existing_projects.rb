# Upgrade from 1.2.x.
#
# Up to 1.2.x the projects for automatic reminders were chosen in the plugin
# settings ("auto_project_ids", empty = all projects) and the per-issue button
# worked in every project. Since 1.3.0 a project takes part when its project
# module "Issue reminders" is enabled. This migration enables the module where
# the old configuration applied, so reminders and the button keep working.
#
# Old (1.2.x) settings are recognised by the "auto_project_ids" key or by the
# missing "summary_send_when_empty" key: the 1.2.x form stored no project key at
# all when no project was ticked ("all projects"), while the 1.3 form always
# posts "summary_send_when_empty". Installs that never saved the plugin settings
# cannot be told apart from fresh installs; enable the module there by hand.
class EnableIssueRemindersModuleForExistingProjects < ActiveRecord::Migration[6.1]
  def up
    setting = Setting.find_by(name: 'plugin_redmine_issue_reminder')
    values  = setting&.value
    return unless values.respond_to?(:key?)
    return unless values.key?('auto_project_ids') || !values.key?('summary_send_when_empty')

    ids = Array(values['auto_project_ids']).map { |v| v.to_s.to_i }.reject(&:zero?)
    if ids.any?
      Project.where(id: ids).each { |project| project.enable_module!(:issue_reminders) }
    elsif !EnabledModule.where(name: 'issue_reminders').exists?
      # "all projects" - unless the module is already in use somewhere, which
      # means the installation has been configured per project already
      Project.active.each { |project| project.enable_module!(:issue_reminders) }
    end

    setting.value = values.except('auto_project_ids').merge('summary_send_when_empty' => values['summary_send_when_empty'] || '1')
    setting.save!
  end

  def down
    # Nothing to undo: the module stays enabled, uninstalling the plugin removes it.
  end
end
