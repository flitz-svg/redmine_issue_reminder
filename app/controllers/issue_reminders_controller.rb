class IssueRemindersController < ApplicationController
  before_action :require_login
  before_action :require_admin, only: [:index, :send_reminders]

  # GET /admin/issue_reminders
  # Lists open, assigned issues of the projects that have the "Issue reminders" module.
  def index
    @projects = RedmineIssueReminder::Selection.projects
    @statuses = IssueStatus.where(is_closed: false).sorted
    @selected_project_ids = params[:project_ids] || []
    @selected_status_ids  = params[:status_ids]  || []
    @days_without_update  = params[:days_without_update].to_i
    settings = RedmineIssueReminder::Selection.settings
    @issues = fetch_issues.to_a.select { |issue| RedmineIssueReminder::Selection.eligible?(issue, settings) }
    @issues_by_user = @issues.group_by(&:assigned_to)
  end

  # POST /admin/issue_reminders/send
  def send_reminders
    issue_ids = params[:issue_ids] || []
    if issue_ids.empty?
      flash[:error] = l(:ir_flash_no_selection)
      redirect_to redmine_ir_panel_path and return
    end
    # Never trust the submitted ids: only issues that are eligible for reminders
    # (open, active assignee, project with the module, project rule)
    settings = RedmineIssueReminder::Selection.settings
    issues = Issue.open.where(id: issue_ids).includes(:assigned_to, :status, :project, :tracker)
                  .select { |issue| RedmineIssueReminder::Selection.eligible?(issue, settings) }
    sent_users = 0
    sent_issues = 0
    errors = []
    issues.group_by(&:assigned_to).each do |user, user_issues|
      begin
        IssueReminderMailer.reminder_email(user, user_issues, sender: User.current).deliver_now
        RedmineIssueReminder::ActivityLog.reminder('bulk', user, user_issues, sender: User.current)
        sent_users += 1
        sent_issues += user_issues.size
      rescue StandardError => e
        RedmineIssueReminder::ActivityLog.reminder('bulk', user, user_issues, sender: User.current, error: e.message)
        errors << "#{user.name}: #{e.message}"
      end
    end
    flash[:notice] = l(:ir_flash_sent, count: sent_users, tickets: sent_issues)
    # Keep the flash small (cookie session): number of failures and the first error only
    flash[:error]  = l(:ir_flash_send_failed, error: "#{errors.size} × — #{errors.first.truncate(200)}") if errors.any?
    redirect_to redmine_ir_panel_path
  end

  # POST /issues/:issue_id/reminder/send  — botón desde el ticket
  def send_single
    @issue = Issue.find(params[:issue_id])

    # Admin, author, assignee, or a role with the :send_issue_reminders permission
    # deny_access renders 403 but returns false, so "deny_access and return" would not return
    return deny_access unless RedmineIssueReminder::Permissions.allowed?(User.current, @issue)

    # Closed, without an active assignee, or outside the configured scope
    unless RedmineIssueReminder::Selection.eligible?(@issue)
      flash[:error] = l(:ir_flash_not_eligible)
      redirect_to issue_path(@issue) and return
    end

    user = @issue.assigned_to

    begin
      IssueReminderMailer.reminder_email(user, [@issue], sender: User.current).deliver_now
    rescue StandardError => e
      RedmineIssueReminder::ActivityLog.reminder('manual', user, [@issue], sender: User.current, error: e.message)
      # The raw error can contain addresses or server names: details for admins only
      flash[:error] = User.current.admin? ? l(:ir_flash_send_failed, error: e.message.truncate(200)) : l(:ir_flash_send_failed_generic)
      redirect_to issue_path(@issue) and return
    end
    RedmineIssueReminder::ActivityLog.reminder('manual', user, [@issue], sender: User.current)
    flash[:notice] = l(:ir_flash_single_sent, name: RedmineIssueReminder::Permissions.recipient_label(User.current, user))
    redirect_to issue_path(@issue)
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  private

  def fetch_issues
    enabled_ids = @projects.map(&:id)
    scope = Issue.open.includes(:assigned_to, :status, :project, :journals)
                 .where.not(assigned_to_id: nil)
                 .where(project_id: enabled_ids)
    scope = scope.where(project_id: @selected_project_ids) if @selected_project_ids.any?
    scope = scope.where(status_id: @selected_status_ids)   if @selected_status_ids.any?
    scope = scope.where('issues.updated_on <= ?', @days_without_update.days.ago) if @days_without_update > 0
    scope.order('issues.updated_on ASC')
  end
end
