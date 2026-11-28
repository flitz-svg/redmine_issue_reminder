namespace :redmine do
  namespace :issue_reminder do
    desc "Envía recordatorios automáticos a usuarios con tickets sin actividad según la configuración del plugin (FORCE=1 ignora el horario, DRY_RUN=1 solo muestra a quién se enviaría)"
    task send: :environment do
      schedule  = RedmineIssueReminder::Schedule
      selection = RedmineIssueReminder::Selection
      reporting = RedmineIssueReminder::Report
      log       = RedmineIssueReminder::ActivityLog
      now       = Time.now
      tag       = "[IssueReminder] #{now.strftime('%Y-%m-%d %H:%M')}"
      force     = ENV['FORCE'].to_s == '1'
      dry_run   = ENV['DRY_RUN'].to_s == '1'

      # Leer configuración guardada en el panel de Automatización
      settings = selection.settings

      unless settings['auto_enabled'] == '1' || dry_run
        puts "#{tag} — recordatorios automáticos desactivados. Saliendo."
        next
      end

      interval   = schedule.interval(settings)
      start_hour = schedule.start_hour(settings)

      if !force && !dry_run && !schedule.due?(now, interval, start_hour)
        next_slot = schedule.format_hour(schedule.next_hour(now, interval, start_hour))
        puts "#{tag} — fuera de horario (cada #{interval} h). Próximo envío: #{next_slot}."
        next
      end

      criteria = selection.criteria(settings)
      if criteria.empty?
        puts "#{tag} — ningún proyecto tiene activado el módulo 'Issue reminders'. Nada que hacer."
        log.run('skipped', "no project has the 'Issue reminders' module enabled") unless dry_run
        next
      end

      puts "#{tag} — iniciando#{' (FORCE=1)' if force}#{' (DRY_RUN=1: no se envía nada)' if dry_run}..."
      all   = ->(list) { list.any? ? list.join(', ') : 'all' } # 'all' also in the audit log (English)
      rules = criteria.map do |c|
        "#{c[:project]}: days=#{c[:days]} trackers=#{all.call(c[:trackers])} statuses=#{all.call(c[:statuses])} " \
          "excluded=#{c[:excluded].any? ? c[:excluded].join(', ') : '-'}"
      end
      rules.each { |rule| puts "[IssueReminder] Regla #{rule}" }
      log.run('started', rules.join(' ; ') + (force ? ' ; FORCE' : '')) unless dry_run

      days_by_project = criteria.to_h { |c| [c[:project_id], c[:days]] }
      issues_by_user  = selection.by_assignee(selection.stale_issues(settings, now))
      report          = reporting.new_report(now, criteria)

      puts '[IssueReminder] Sin tickets que cumplan el criterio.' if issues_by_user.empty?

      issues_by_user.each do |user, user_issues|
        if dry_run
          puts "[IssueReminder] (simulación) #{user.mail} — #{user_issues.size} ticket(s): #{user_issues.map { |i| "##{i.id}" }.join(' ')}"
          reporting.add(report, user, user_issues)
          next
        end
        # The email says "no activity for N days or more": with issues from
        # several projects, N is the smallest threshold among them.
        days = user_issues.map { |i| days_by_project[i.project_id] }.compact.min
        begin
          IssueReminderMailer.reminder_email(user, user_issues, days: days).deliver_now
          log.reminder('automatic', user, user_issues)
          reporting.add(report, user, user_issues)
          puts "[IssueReminder] ✓ #{user.mail} — #{user_issues.size} ticket(s)"
        rescue => e
          log.reminder('automatic', user, user_issues, error: e.message)
          reporting.add(report, user, user_issues, error: e.message)
          puts "[IssueReminder] ✗ #{user.mail}: #{e.message}"
        end
      end

      total = reporting.view(report)
      puts "[IssueReminder] Finalizado. #{dry_run ? 'Se enviarían' : 'Enviados'}: #{total[:sent].size} (#{total[:issue_count]} ticket(s))"

      # Summaries: each recipient only gets the projects where they may see it
      selection.summary_recipients(settings).each do |recipient, project_ids|
        view = reporting.view(report, project_ids)
        next unless view[:sent].any? || view[:failed].any? || settings['summary_send_when_empty'] == '1'

        if dry_run
          puts "[IssueReminder] (simulación) resumen -> #{recipient.mail} (#{view[:criteria].map { |c| c[:project] }.join(', ')}: " \
               "#{view[:sent].size} persona(s), #{view[:issue_count]} ticket(s))"
          next
        end
        begin
          IssueReminderMailer.summary_email(recipient, view).deliver_now
          log.summary(recipient, view[:issue_count])
          puts "[IssueReminder] ✓ resumen -> #{recipient.mail}"
        rescue => e
          log.summary(recipient, view[:issue_count], error: e.message)
          puts "[IssueReminder] ✗ resumen -> #{recipient.mail}: #{e.message}"
        end
      end

      unless dry_run
        log.run('finished', "reminder emails sent=#{total[:sent].size} failed=#{total[:failed].size} issues=#{total[:issue_count]}")
      end
    end
  end
end
