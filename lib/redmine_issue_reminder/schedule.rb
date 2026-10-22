module RedmineIssueReminder
  # Programación de los envíos automáticos.
  #
  # Con una frecuencia > 0 el cron del servidor ejecuta la tarea rake cada hora
  # y este módulo decide si en esa hora corresponde enviar, según la frecuencia
  # y la hora de inicio configuradas en Administración → Plugins. Así, cambiar
  # la frecuencia desde Redmine no requiere tocar el crontab.
  #
  # Con frecuencia 0 no hay programación interna: cada ejecución del cron envía
  # (comportamiento de las versiones anteriores a 1.2).
  module Schedule
    # Solo divisores de 24, para que los horarios se repitan igual todos los días.
    INTERVALS          = [0, 1, 2, 3, 4, 6, 8, 12, 24].freeze
    DEFAULT_INTERVAL   = 0
    DEFAULT_START_HOUR = 8
    HOURLY_CRON        = '0 * * * *'.freeze

    module_function

    def interval(settings)
      value = settings['auto_interval_hours'].to_i
      INTERVALS.include?(value) ? value : DEFAULT_INTERVAL
    end

    def start_hour(settings)
      raw = settings['auto_start_hour'].to_s
      raw.match?(/\A\d{1,2}\z/) && raw.to_i < 24 ? raw.to_i : DEFAULT_START_HOUR
    end

    # Horas del día (0–23) en que corresponde enviar, en orden.
    def hours(interval, start_hour)
      return [] if interval.zero?

      (0...24).select { |h| ((h - start_hour) % interval).zero? }
    end

    def due?(time, interval, start_hour)
      interval.zero? || ((time.hour - start_hour) % interval).zero?
    end

    def next_hour(time, interval, start_hour)
      slots = hours(interval, start_hour)
      slots.find { |h| h > time.hour } || slots.first
    end

    def cron_expression(interval, start_hour)
      interval.zero? ? "0 #{start_hour} * * *" : HOURLY_CRON
    end

    def format_hour(hour)
      format('%02d:00', hour)
    end
  end
end
