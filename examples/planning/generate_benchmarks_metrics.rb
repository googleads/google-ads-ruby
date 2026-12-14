#!/usr/bin/env ruby
# Encoding: utf-8
#
# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# This example demonstrates how to discover available YouTube benchmark
# metadata and generate competitive benchmark metrics (including percentile
# tiers and optional date breakdowns) using BenchmarksService.
#
# Note: BenchmarksService is only available to allowlisted accounts, must be
# called with a client customer ID (not a manager account ID), and requires
# AdditionalApplicationInfo (request an application_id from your Google
# representative) on every request.

require 'optparse'
require 'google/ads/google_ads'

# [START generate_benchmarks_metrics]
BENCHMARKS_DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
BENCHMARKS_APPLICATION_INSTANCES = %i[DEVELOPMENT_AND_TESTING PRODUCTION].freeze

def generate_benchmarks_metrics(
  customer_id,
  application_id,
  category_id = '10176', # /Apparel/Clothing
  location_id = '2840', # United States
  benchmarks_group = 'YouTube Benchmarks Group',
  start_date = nil,
  end_date = nil,
  application_instance = :DEVELOPMENT_AND_TESTING
)
  validate_benchmarks_date_range(start_date, end_date)

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.strip.tr('-', '')
  application_info = build_application_info(client, application_id, application_instance)
  benchmarks_service = client.service.benchmarks

  list_benchmarks_metadata(benchmarks_service, application_info)
  fetch_benchmarks_metrics(
    client,
    benchmarks_service,
    cleaned_customer_id,
    application_info,
    category_id,
    location_id,
    benchmarks_group,
    start_date,
    end_date,
  )
end

def build_application_info(client, application_id, application_instance)
  cleaned_application_id = application_id.to_s.strip
  if cleaned_application_id.empty?
    raise ArgumentError, 'application_id must be provided for BenchmarksService requests.'
  end

  normalized_instance = application_instance.to_s.strip.upcase.to_sym
  unless BENCHMARKS_APPLICATION_INSTANCES.include?(normalized_instance)
    raise ArgumentError, "Unsupported application_instance '#{application_instance}'. " \
      "Expected one of: #{BENCHMARKS_APPLICATION_INSTANCES.join(', ')}"
  end

  client.resource.additional_application_info do |info|
    info.application_id = cleaned_application_id
    info.application_instance = normalized_instance
  end
end

def validate_benchmarks_date_range(start_date, end_date)
  cleaned_start = start_date.to_s.strip
  cleaned_end = end_date.to_s.strip
  return if cleaned_start.empty? && cleaned_end.empty?

  if cleaned_start.empty? ^ cleaned_end.empty?
    raise ArgumentError, 'Both start_date and end_date must be provided together.'
  end

  unless BENCHMARKS_DATE_FORMAT.match?(cleaned_start) && BENCHMARKS_DATE_FORMAT.match?(cleaned_end)
    raise ArgumentError, 'start_date and end_date must use YYYY-MM-DD format.'
  end

  if cleaned_start > cleaned_end
    raise ArgumentError,
      "start_date (#{cleaned_start}) must not be after end_date (#{cleaned_end})."
  end
end

def list_benchmarks_metadata(benchmarks_service, application_info)
  dates_response = benchmarks_service.list_benchmarks_available_dates(
    application_info: application_info,
  )
  if dates_response.supported_dates
    puts 'Supported benchmark dates: ' \
      "#{dates_response.supported_dates.start_date} to " \
      "#{dates_response.supported_dates.end_date}"
  end
  if dates_response.supported_dates_for_all_metrics
    puts 'Supported dates for all metrics (including share metrics): ' \
      "#{dates_response.supported_dates_for_all_metrics.start_date} to " \
      "#{dates_response.supported_dates_for_all_metrics.end_date}"
  end

  locations_response = benchmarks_service.list_benchmarks_locations(
    application_info: application_info,
  )
  puts "Available benchmark locations (#{locations_response.benchmarks_locations.size} total):"
  locations_response.benchmarks_locations.first(5).each do |loc|
    puts "  - #{loc.location_name} (#{loc.location_type}): " \
      "#{loc.location_info&.geo_target_constant}"
  end

  products_response = benchmarks_service.list_benchmarks_products(
    application_info: application_info,
  )
  puts "Available benchmark products (#{products_response.benchmarks_products.size} total):"
  products_response.benchmarks_products.first(5).each do |product|
    puts "  - #{product.product_name} (code: #{product.product_code}, " \
      "objective: #{product.marketing_objective})"
  end

  sources_response = benchmarks_service.list_benchmarks_sources(
    benchmarks_sources: %i[INDUSTRY_VERTICAL CATEGORY],
    application_info: application_info,
  )
  all_sources = sources_response.benchmarks_sources
  puts "Available benchmark sources (#{all_sources.size} total):"
  all_sources.select(&:industry_vertical_info).first(3).each do |source|
    vertical = source.industry_vertical_info
    puts "  - [INDUSTRY_VERTICAL] #{vertical.industry_vertical_name} " \
      "(ID: #{vertical.industry_vertical_id})"
  end
  all_sources.select(&:category_info).first(3).each do |source|
    category = source.category_info
    puts "  - [CATEGORY] #{category.category_path} (ID: #{category.category_id})"
  end
end

def fetch_benchmarks_metrics(
  client,
  benchmarks_service,
  customer_id,
  application_info,
  category_id,
  location_id,
  benchmarks_group,
  start_date,
  end_date
)
  location = client.resource.location_info do |loc|
    loc.geo_target_constant = client.path.geo_target_constant(location_id.to_s.strip)
  end

  # Select all_advertisers scoped by category_filter to unlock share_metrics
  # and percentile_metrics.
  benchmarks_source = client.resource.benchmarks_source do |source|
    source.all_advertisers = true
  end

  category_filter = client.resource.category_filter do |filter|
    filter.category_ids << category_id.to_s.strip
  end

  product_filter = client.resource.product_filter do |filter|
    filter.marketing_objective_list = client.resource.marketing_objective_list do |list|
      list.marketing_objectives.push(:AWARENESS, :CONSIDERATION)
    end
  end

  request_args = {
    customer_id: customer_id,
    application_info: application_info,
    location: location,
    benchmarks_source: benchmarks_source,
    category_filter: category_filter,
    product_filter: product_filter,
    customer_benchmarks_group: benchmarks_group,
    supplemental_data: [:PERCENTILE_DATA],
  }

  # Date breakdowns require an explicit date_range aligned to the selected
  # time granularity boundaries (e.g., first to last day of calendar months).
  cleaned_start = start_date.to_s.strip
  cleaned_end = end_date.to_s.strip
  if !cleaned_start.empty? && !cleaned_end.empty?
    request_args[:date_range] = client.resource.date_range do |range|
      range.start_date = cleaned_start
      range.end_date = cleaned_end
    end
    request_args[:breakdown_definition] = client.resource.breakdown_definition do |bd|
      bd.date_breakdown = :MONTH
    end
  end

  response = benchmarks_service.generate_benchmarks_metrics(**request_args)
  print_benchmarks_response(response)
end

def print_benchmarks_response(response)
  customer_metrics = response.customer_metrics
  if customer_metrics
    rates = customer_metrics.average_rate_metrics
    if rates
      puts format(
        'Customer average CPM: %.2f, CTR: %.4f, TrueView view rate: %.4f',
        rates.average_cpm,
        rates.click_through_rate,
        rates.trueview_view_rate,
      )
    end

    shares = customer_metrics.share_metrics
    if shares
      puts format(
        'Customer share of voice: %.4f, share of spend: %.4f',
        shares.share_of_voice,
        shares.share_of_spend,
      )
    end

    totals = customer_metrics.aggregate_metrics
    if totals
      puts format(
        'Customer totals - Cost: %.2f, Impressions: %.0f, Clicks: %.0f',
        totals.cost,
        totals.impressions,
        totals.clicks,
      )
    end

    percentiles = customer_metrics.percentile_metrics
    if percentiles
      puts 'Customer competitive percentile tiers: ' \
        "Cost=#{percentiles.cost_percentile_tier}, " \
        "Impressions=#{percentiles.impressions_percentile_tier}, " \
        "Clicks=#{percentiles.clicks_percentile_tier}"
    end
  end

  benchmark_rates = response.average_benchmarks_metrics&.average_rate_metrics
  if benchmark_rates
    puts format(
      'Benchmark peer average CPM: %.2f, CTR: %.4f, TrueView view rate: %.4f',
      benchmark_rates.average_cpm,
      benchmark_rates.click_through_rate,
      benchmark_rates.trueview_view_rate,
    )
  end

  response.breakdown_metrics.each do |entry|
    dates = entry.breakdown_key&.dates
    period = dates ? "#{dates.start_date}..#{dates.end_date}" : 'period'
    cpm = entry.customer_metrics&.average_rate_metrics&.average_cpm || 0.0
    peer_cpm = entry.average_benchmarks_metrics&.average_rate_metrics&.average_cpm || 0.0
    puts format('Breakdown [%s] - Customer CPM: %.2f, Peer CPM: %.2f', period, cpm, peer_cpm)
  end
end
# [END generate_benchmarks_metrics]

if __FILE__ == $PROGRAM_NAME
  options = {}
  # The following parameter(s) should be provided to run the example. You can
  # either specify these by changing the INSERT_XXX_ID_HERE values below, or on
  # the command line.
  #
  # Parameters passed on the command line will override any parameters set in
  # code.
  #
  # Running the example with -h will print the command line usage.
  options[:customer_id] = 'INSERT_CUSTOMER_ID_HERE'
  options[:application_id] = 'INSERT_APPLICATION_ID_HERE'
  options[:application_instance] = 'DEVELOPMENT_AND_TESTING'
  options[:category_id] = '10176'
  options[:location_id] = '2840'
  options[:benchmarks_group] = 'YouTube Benchmarks Group'
  options[:start_date] = nil
  options[:end_date] = nil

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads client customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-a', '--application-id APPLICATION-ID', String,
      'Google-assigned application_id required for BenchmarksService requests.') do |v|
      options[:application_id] = v
    end

    opts.on('-i', '--application-instance INSTANCE', String,
      "Application instance (#{BENCHMARKS_APPLICATION_INSTANCES.join(', ')}; " \
      'defaults to DEVELOPMENT_AND_TESTING).') do |v|
      options[:application_instance] = v
    end

    opts.on('-k', '--category-id CATEGORY-ID', String,
      'Benchmark product & service category ID (defaults to 10176).') do |v|
      options[:category_id] = v
    end

    opts.on('-L', '--location-id LOCATION-ID', String,
      'Geo target constant ID (defaults to 2840 for United States).') do |v|
      options[:location_id] = v
    end

    opts.on('-g', '--benchmarks-group GROUP-NAME', String,
      'User-defined name for the customer benchmarks group.') do |v|
      options[:benchmarks_group] = v
    end

    opts.on('-s', '--start-date YYYY-MM-DD', String,
      'Optional month-aligned start date (YYYY-MM-DD) for monthly breakdown.') do |v|
      options[:start_date] = v
    end

    opts.on('-e', '--end-date YYYY-MM-DD', String,
      'Optional month-aligned end date (YYYY-MM-DD) for monthly breakdown.') do |v|
      options[:end_date] = v
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id application_id].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    generate_benchmarks_metrics(
      options.fetch(:customer_id),
      options.fetch(:application_id),
      options[:category_id],
      options[:location_id],
      options[:benchmarks_group],
      options[:start_date],
      options[:end_date],
      options[:application_instance],
    )
  rescue Google::Ads::GoogleAds::Errors::GoogleAdsError => e
    unless e.failure.request_id.to_s.empty?
      $stderr.printf("Request with ID '%s' failed with errors:\n", e.failure.request_id)
    end
    e.failure.errors.each do |error|
      $stderr.printf("Error with message: %s\n", error.message)
      if error.location
        error.location.field_path_elements.each do |field_path_element|
          $stderr.printf("\tOn field: %s\n", field_path_element.field_name)
        end
      end
      error.error_code.to_h.each do |k, v|
        next if v == :UNSPECIFIED

        $stderr.printf("\tType: %s\n\tCode: %s\n", k, v)
      end
    end
    raise
  end
end
