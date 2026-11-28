class IssueReminderMailer < ActionMailer::Base
  include Redmine::I18n
  helper { include Redmine::I18n }

  # options[:sender] - the user who pressed a reminder button (manual reminder);
  #                     nil for the automatic run.
  # options[:days]   - inactivity threshold of the automatic run (default: setting).
  # (An options hash rather than keyword arguments: ActionMailer on Rails 6.1 /
  # Redmine 5.1 does not pass keyword arguments to mailer actions.)
  def reminder_email(user, issues, options = {})
    @user   = user
    @sender = options[:sender]
    @days   = options[:days] || RedmineIssueReminder::Selection.days(RedmineIssueReminder::Selection.settings)
    @multi_project = issues.map(&:project_id).uniq.size > 1

    with_recipient_language(user) do
      due_state = RedmineIssueReminder::DueState
      today     = user.today
      now       = Time.now

      @rows = issues.map do |issue|
        state, days = due_state.classify(issue, today, now)
        {
          issue:     issue,
          state:     state,
          style:     due_state::STYLES[state],
          due_label: due_label(state, days)
        }
      end
      @rows.sort_by! { |row| due_state.sort_key(row[:issue], row[:state]) }

      # [[estado, etiqueta], ...] solo para los estados presentes, en orden de urgencia
      @summary = due_state::ORDER.filter_map do |state|
        count = @rows.count { |row| row[:state] == state }
        next if count.zero?

        [state, l(:"ir_due_summary_#{state}", count: count, days: due_state::STALE_THRESHOLDS[state])]
      end

      headers['Auto-Submitted'] = 'auto-generated'
      mail(
        to:      user.mail,
        from:    Setting.mail_from,
        subject: if @sender
                   l(:ir_mail_subject_manual, name: @sender.name, count: @rows.size)
                 else
                   l(:ir_mail_subject_auto, count: @rows.size, days: @days)
                 end
      )
    end
  end

  # Summary for the people who oversee reminders in their projects.
  # report: RedmineIssueReminder::Report.view - { run_at:, sent:, failed:, groups:,
  #         issue_count:, criteria: }
  def summary_email(recipient, report)
    @user   = recipient
    @report = report

    with_recipient_language(recipient) do
      headers['Auto-Submitted'] = 'auto-generated'
      mail(
        to:      recipient.mail,
        from:    Setting.mail_from,
        subject: l(:ir_summary_subject, count: report[:sent].size, issues: report[:issue_count])
      )
    end
  end

  private

  # Render in the recipient's language, then restore the caller's language:
  # ActionMailer renders inside the action, and the request (e.g. the flash
  # message after a manual reminder) must stay in the sender's language.
  def with_recipient_language(user)
    previous = ::I18n.locale
    set_language_if_valid(user.language.presence || Setting.default_language)
    yield
  ensure
    ::I18n.locale = previous
  end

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
