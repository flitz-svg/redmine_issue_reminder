module RedmineIssueReminder
  # Estado de atención de cada ticket, para colorear el correo.
  #
  # - Con fecha límite (due_date): según cuánto falta para el vencimiento.
  # - Sin fecha límite: según los días sin actividad (issues.updated_on, el mismo
  #   criterio que usa el envío automático para decidir a quién recordar).
  #
  # Los colores de acento son los que Redmine usa por defecto:
  #   #cc2222 → fecha vencida (lista de tickets y vista del ticket: .overdue .due_date)
  #   #f66914 → atrasado / "behind schedule" (Gantt)
  #   #00c600 → en plazo (Gantt: .task_done)
  #   #aaaaaa → sin datos de plazo (Gantt: .task_todo)
  # "strong" es un tono más oscuro del mismo color, legible con texto blanco
  # (insignias) o como texto; "soft" es el fondo suave para filas y resúmenes.
  module DueState
    SOON_DAYS           = 3  # con fecha: vence hoy o en los próximos N días → naranja
    STALE_WARNING_DAYS  = 7  # sin fecha: N días o más sin actividad → naranja
    STALE_CRITICAL_DAYS = 30 # sin fecha: N días o más sin actividad → rojo

    RED    = { color: '#cc2222', strong: '#aa1c1c', soft: '#fdecec', tint: true  }.freeze
    ORANGE = { color: '#f66914', strong: '#a84300', soft: '#fef1e7', tint: false }.freeze
    GREEN  = { color: '#00c600', strong: '#1a7a1a', soft: '#e9f8e9', tint: false }.freeze
    GRAY   = { color: '#aaaaaa', strong: '#6b6b6b', soft: '#f1f1f1', tint: false }.freeze

    # El orden de las claves es el orden de urgencia en el correo.
    STYLES = {
      overdue:        RED,
      stale_critical: RED,
      soon:           ORANGE,
      stale_warning:  ORANGE,
      on_track:       GREEN,
      none:           GRAY
    }.freeze

    ORDER = STYLES.keys.freeze

    # Umbral que muestra el resumen de cada estado por inactividad.
    STALE_THRESHOLDS = { stale_critical: STALE_CRITICAL_DAYS, stale_warning: STALE_WARNING_DAYS }.freeze

    FAR_FUTURE = Date.new(9999, 12, 31)

    module_function

    # Devuelve [estado, días]:
    # - con fecha límite, días hasta el vencimiento (negativo = vencido);
    # - sin fecha límite, días completos sin actividad;
    # - ticket cerrado, [:none, nil] (sin resaltar).
    def classify(issue, today, now = Time.now)
      return [:none, nil] if issue.closed?

      due = issue.due_date
      return classify_idle(issue, now) if due.nil?

      days = (due - today).to_i
      state =
        if days.negative?        then :overdue
        elsif days <= SOON_DAYS  then :soon
        else                          :on_track
        end
      [state, days]
    end

    def classify_idle(issue, now)
      days = idle_days(issue, now)
      state =
        if days >= STALE_CRITICAL_DAYS   then :stale_critical
        elsif days >= STALE_WARNING_DAYS then :stale_warning
        else                                  :none
        end
      [state, days]
    end

    def idle_days(issue, now)
      [((now - issue.updated_on) / 86_400).floor, 0].max
    end

    # Más urgente primero; dentro de cada estado, el vencimiento más próximo
    # (o el más atrasado) y luego el ticket con más tiempo sin actividad.
    def sort_key(issue, state)
      [ORDER.index(state), issue.due_date || FAR_FUTURE, issue.updated_on.to_i, issue.id]
    end
  end
end
