module RedmineIssueReminder
  # Who may send a one-off reminder from an issue (the "Send reminder" button).
  #
  # Two conditions, both required:
  #
  # 1. The issue is eligible for reminders at all (Selection.eligible?): open,
  #    assigned to an active user with an email address, in a project with the
  #    "Issue reminders" module, and matching that project's trackers/statuses.
  # 2. The user is allowed (allowed?): administrators, the issue author and the
  #    assignee (original behaviour), or anyone whose role in the issue's project
  #    has the :send_issue_reminders permission. Non-admins must be able to see
  #    the issue.
  module Permissions
    module_function

    def can_send_single?(user, issue, settings = Selection.settings)
      Selection.eligible?(issue, settings) && allowed?(user, issue)
    end

    def allowed?(user, issue)
      return false unless user&.logged? && issue
      return true if user.admin?
      return false unless issue.visible?(user)

      issue.author_id == user.id ||
        issue.assigned_to_id == user.id ||
        user.allowed_to?(:send_issue_reminders, issue.project)
    end

    # How the assignee is shown to the viewer in the confirmation dialog and the
    # flash message: with the email address only for administrators, or when the
    # assignee does not hide it (My account -> Hide my email address).
    def recipient_label(viewer, user)
      show_mail = viewer&.admin? || !user.pref.hide_mail
      show_mail ? "#{user.name} (#{user.mail})" : user.name
    end
  end
end
