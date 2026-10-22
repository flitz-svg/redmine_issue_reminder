class IssueReminderMailer < ActionMailer::Base
  include Redmine::I18n
  helper { include Redmine::I18n }

  def reminder_email(user, issues)
    @user = user
    set_language_if_valid(user.language.presence || Setting.default_language)

    due_state = RedmineIssueReminder::DueState
    today     = user.today
    now       = Time.now

    @rows = issues.map do |issue|
      state, days = due_state.classify(issue, today, now)
      {
        issue:     issue,
        state:     state,
        style:     due_state::STYLES[state],
        due_label: due_label(state, days),
        last_note: issue.journals.select { |j| j.notes.present? }.max_by(&:created_on)
      }
    end
    @rows.sort_by! { |row| due_state.sort_key(row[:issue], row[:state]) }

    # [[estado, etiqueta], ...] solo para los estados presentes, en orden de urgencia
    @summary = due_state::ORDER.filter_map do |state|
      count = @rows.count { |row| row[:state] == state }
      next if count.zero?

      [state, l(:"ir_due_summary_#{state}", count: count, days: due_state::STALE_THRESHOLDS[state])]
    end

    mail(
      to:      user.mail,
      from:    Setting.mail_from,
      subject: l(:ir_mail_subject, count: @rows.size)
    )
  end

  private

  # Etiqueta de la insignia de la columna "Vencimiento". Sin fecha límite muestra
  # los días sin actividad; un ticket cerrado (days = nil) no lleva insignia.
  def due_label(state, days)
    case state
    when :overdue  then l(:ir_due_overdue, count: -days)
    when :soon     then days.zero? ? l(:ir_due_today) : l(:ir_due_in, count: days)
    when :on_track then l(:ir_due_on_track)
    else days && l(:ir_idle_days, count: days)
    end
  end
end
