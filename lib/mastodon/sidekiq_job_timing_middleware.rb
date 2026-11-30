# frozen_string_literal: true

# Reports when each CustomFeeds and Recommendations job last finished, by result, to the
# prometheus_exporter (`custom_feed_job_last_run_timestamp_seconds`). Cumulative job counters
# can't tell whether a scheduled job is still running on time; this gauge can.
class Mastodon::SidekiqJobTimingMiddleware
  JOB_PATTERN = /\A(CustomFeeds|Recommendations)::/

  def initialize(client: nil)
    @client = client
  end

  def call(_worker, job, _queue)
    job_name = job['wrapped'] || job['class']
    return yield unless JOB_PATTERN.match?(job_name.to_s)

    begin
      result = yield
    rescue
      report(job_name, 'failure')
      raise
    end
    report(job_name, 'success')
    result
  end

  private

  def report(job_name, result)
    client.send_json(type: 'recommendations', metric: 'job_last_run', job_name: job_name, result: result, value: Time.now.to_f)
  rescue => e
    # A metrics outage must never fail or retry the job itself.
    warn "SidekiqJobTimingMiddleware: #{e.class}: #{e.message}"
  end

  def client
    @client ||= PrometheusExporter::Client.default
  end
end
