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
# This example checks Local Services eligibility for a Google Business Profile
# listing using LocalServicesEligibilityService and atomically creates a Local
# Services Performance Max (pay-per-lead) campaign using GoogleAdsService.Mutate.
#
# Prerequisites:
# 1) Accept the Local Services Terms of Service in the Google Ads UI.
# 2) Link a Google Business Profile to the account so a LOCATION_SYNC AssetSet
#    and synced LOCATION Asset exist for the target listing_id.
# 3) Only one non-removed Local Services Performance Max campaign is allowed
#    per customer account, and country_code must be 'US'.

require 'optparse'
require 'securerandom'
require 'google/ads/google_ads'

# [START add_local_services_pmax_campaign]
GLS_BUDGET_TEMP_ID = '-1'
GLS_CAMPAIGN_TEMP_ID = '-2'
GLS_LOCATION_GROUP_TEMP_ID = '-3'
GLS_ASSET_GROUP_TEMP_ID = '-4'

GLS_DEFAULT_SERVICE_AREA_GEO_ID = '1014221' # Mountain View, CA (sub-national US)
GLS_US_COUNTRY_GEO_ID = '2840'
GLS_DEFAULT_CATEGORY_ID = 'xcat:service_area_business_plumber'
GLS_DEFAULT_SERVICE_ID = 'install_faucet'
GLS_ENGLISH_LANGUAGE_ID = '1000'

GLS_INT64_SIGN_BIT = 1 << 63
GLS_UINT64_MODULUS = 1 << 64
GLS_UINT64_MAX = GLS_UINT64_MODULUS - 1

def add_local_services_pmax_campaign(
  customer_id,
  listing_id,
  location_asset_id,
  location_sync_asset_set_id,
  service_area_geo_id = GLS_DEFAULT_SERVICE_AREA_GEO_ID,
  category_id = nil,
  service_id = nil,
  phone_number = nil,
  founding_year = nil
)
  normalized_listing_str, signed_listing_id = parse_listing_id(listing_id)
  cleaned_asset_id = parse_positive_integer(location_asset_id, 'location_asset_id').to_s
  parsed_asset_set_id = parse_positive_integer(
    location_sync_asset_set_id,
    'location_sync_asset_set_id',
  )
  cleaned_geo_id = parse_positive_integer(service_area_geo_id, 'service_area_geo_id').to_s
  if cleaned_geo_id == GLS_US_COUNTRY_GEO_ID
    raise ArgumentError,
      'service_area_geo_id must target a sub-national US location (city, county, ' \
      'postal code, or DMA), not country-level US (2840).'
  end

  parsed_founding_year = if founding_year.to_s.strip.empty?
    nil
  else
    parse_positive_integer(founding_year, 'founding_year')
  end

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.strip.tr('-', '')

  eligibility = check_listing_eligibility(client, cleaned_customer_id, normalized_listing_str)
  unless eligibility.eligible
    puts "Listing '#{normalized_listing_str}' is not currently eligible for Local Services:"
    eligibility.suggestion_reasons.each do |reason|
      puts "  - #{reason.short_text}: #{reason.long_text}"
    end
    return
  end

  resolved_category_id, resolved_service_id, resolved_callout_id =
    resolve_category_and_service(eligibility, category_id, service_id)

  mutate_operations = build_atomic_mutate_operations(
    client: client,
    customer_id: cleaned_customer_id,
    listing_id: signed_listing_id,
    location_asset_id: cleaned_asset_id,
    location_sync_asset_set_id: parsed_asset_set_id,
    service_area_geo_id: cleaned_geo_id,
    category_id: resolved_category_id,
    service_id: resolved_service_id,
    callout_id: resolved_callout_id,
    phone_number: phone_number,
    founding_year: parsed_founding_year,
  )

  response = client.service.google_ads.mutate(
    customer_id: cleaned_customer_id,
    mutate_operations: mutate_operations,
  )

  puts "Created Local Services PMax resources (#{response.mutate_operation_responses.size}):"
  print_mutate_results(response.mutate_operation_responses)
end

def parse_listing_id(listing_id)
  cleaned = listing_id.to_s.strip
  unless cleaned.match?(/\A-?\d+\z/)
    raise ArgumentError, "listing_id must be a non-zero 64-bit integer, got '#{listing_id}'."
  end

  raw_value = Integer(cleaned, 10)
  if raw_value.zero? || raw_value < -GLS_INT64_SIGN_BIT || raw_value > GLS_UINT64_MAX
    raise ArgumentError, "listing_id must be a non-zero 64-bit integer, got '#{listing_id}'."
  end

  # Google Business Profile listing IDs are unsigned 64-bit integers (uint64),
  # whereas LocalServicesPmaxCampaignSettings.listing_id is a signed int64 field.
  signed_value = raw_value >= GLS_INT64_SIGN_BIT ? raw_value - GLS_UINT64_MODULUS : raw_value
  [raw_value.to_s, signed_value]
end

def parse_positive_integer(value, field_name)
  cleaned = value.to_s.strip
  unless cleaned.match?(/\A\d+\z/)
    raise ArgumentError, "#{field_name} must be a positive integer, got '#{value}'."
  end

  parsed = Integer(cleaned, 10)
  raise ArgumentError, "#{field_name} must be a positive integer, got '#{value}'." if parsed <= 0

  parsed
end

def check_listing_eligibility(client, customer_id, listing_id)
  response = client.service.local_services_eligibility.check_local_services_eligibility(
    customer_id: customer_id,
    listing_id: listing_id.to_s,
  )
  puts "Listing '#{listing_id}' Local Services eligibility: #{response.eligible}"
  response.eligible_goals.each do |goal|
    category_names = goal.categories.map { |cat| "#{cat.display_name} (#{cat.category_id})" }
    puts "  Eligible lead type #{goal.lead_type}: #{category_names.join(', ')}"
  end
  response
end

def resolve_category_and_service(eligibility, category_id, service_id)
  categories = eligibility.eligible_goals.flat_map(&:categories)
  requested_category = category_id.to_s.strip
  selected_category = if requested_category.empty?
    categories.find { |cat| !cat.category_id.to_s.strip.empty? }
  else
    categories.find { |cat| cat.category_id == requested_category }
  end

  resolved_category = if requested_category.empty?
    selected_category ? selected_category.category_id : GLS_DEFAULT_CATEGORY_ID
  else
    requested_category
  end

  requested_service = service_id.to_s.strip
  resolved_service = if requested_service.empty?
    eligible_service = selected_category&.job_types&.find { |jt| !jt.to_s.strip.empty? }
    if eligible_service
      eligible_service
    elsif resolved_category == GLS_DEFAULT_CATEGORY_ID
      GLS_DEFAULT_SERVICE_ID
    else
      raise ArgumentError,
        "No eligible job type found for category '#{resolved_category}'. " \
        'Provide one explicitly with --service-id.'
    end
  else
    requested_service
  end

  # Callouts are optional and vertical-specific; omit when none are returned
  # for the selected category instead of falling back to a hardcoded value.
  resolved_callout = selected_category&.callouts&.find { |callout| !callout.to_s.strip.empty? }

  [resolved_category, resolved_service, resolved_callout]
end

def build_atomic_mutate_operations(
  client:,
  customer_id:,
  listing_id:,
  location_asset_id:,
  location_sync_asset_set_id:,
  service_area_geo_id:,
  category_id:,
  service_id:,
  callout_id:,
  phone_number:,
  founding_year: nil
)
  budget_rn = client.path.campaign_budget(customer_id, GLS_BUDGET_TEMP_ID)
  campaign_rn = client.path.campaign(customer_id, GLS_CAMPAIGN_TEMP_ID)
  asset_set_rn = client.path.asset_set(customer_id, GLS_LOCATION_GROUP_TEMP_ID)
  asset_group_rn = client.path.asset_group(customer_id, GLS_ASSET_GROUP_TEMP_ID)

  [
    build_budget_operation(client, budget_rn),
    build_campaign_operation(
      client,
      campaign_rn,
      budget_rn,
      listing_id,
      phone_number,
      founding_year,
    ),
    *build_campaign_criteria_operations(client, campaign_rn, service_area_geo_id),
    *build_location_asset_set_operations(
      client,
      customer_id,
      campaign_rn,
      asset_set_rn,
      location_sync_asset_set_id,
      location_asset_id,
    ),
    build_asset_group_operation(client, campaign_rn, asset_group_rn, category_id, callout_id),
    build_asset_group_signal_operation(client, asset_group_rn, service_id),
  ]
end

def build_budget_operation(client, budget_rn)
  client.operation.mutate do |m|
    m.campaign_budget_operation = client.operation.create_resource.campaign_budget do |cb|
      cb.resource_name = budget_rn
      cb.name = "Local Services PMax Budget #{SecureRandom.uuid}"
      cb.amount_micros = 50_000_000
      cb.delivery_method = :STANDARD
      cb.explicitly_shared = false
    end
  end
end

def build_campaign_operation(
  client,
  campaign_rn,
  budget_rn,
  listing_id,
  phone_number,
  founding_year = nil
)
  client.operation.mutate do |m|
    m.campaign_operation = client.operation.create_resource.campaign do |c|
      c.resource_name = campaign_rn
      c.name = "Local Services PMax Campaign #{SecureRandom.uuid}"
      c.advertising_channel_type = :PERFORMANCE_MAX
      c.status = :PAUSED
      c.campaign_budget = budget_rn
      c.brand_guidelines_enabled = false
      c.contains_eu_political_advertising = :DOES_NOT_CONTAIN_EU_POLITICAL_ADVERTISING
      c.maximize_conversions = client.resource.maximize_conversions

      c.pmax_campaign_settings = client.resource.pmax_campaign_settings do |pmax|
        pmax.local_services_enabled = true
        pmax.local_services_pmax_campaign_settings =
          client.resource.local_services_pmax_campaign_settings do |ls|
            ls.country_code = 'US'
            ls.listing_id = listing_id
            # Optional: business establishment year (displays the public
            # "In business since..." trust badge). Only set when supplied so
            # campaigns do not publish a placeholder founding year.
            ls.founding_year = founding_year unless founding_year.nil?
            # Optional: controls whether the campaign receives leads from
            # navigational searches for your business brand name.
            ls.navigational_query_leads_enabled = true
            cleaned_phone = phone_number.to_s.strip
            unless cleaned_phone.empty?
              ls.phone_numbers << client.resource.local_services_phone_number do |pn|
                pn.phone_number = cleaned_phone
                pn.country_code = 'US'
                pn.phone_number_type = :DESTINATION_PHONE_NUMBER_FOR_ADS
              end
            end
          end
      end
    end
  end
end

def build_campaign_criteria_operations(client, campaign_rn, service_area_geo_id)
  language_op = client.operation.mutate do |m|
    m.campaign_criterion_operation = client.operation.create_resource.campaign_criterion do |cc|
      cc.campaign = campaign_rn
      cc.language = client.resource.language_info do |lang|
        lang.language_constant = client.path.language_constant(GLS_ENGLISH_LANGUAGE_ID)
      end
    end
  end

  # Country-level targeting is rejected for Local Services campaigns; target a
  # city, county, postal code, or DMA within the US instead.
  location_op = client.operation.mutate do |m|
    m.campaign_criterion_operation = client.operation.create_resource.campaign_criterion do |cc|
      cc.campaign = campaign_rn
      cc.location = client.resource.location_info do |loc|
        loc.geo_target_constant = client.path.geo_target_constant(service_area_geo_id)
      end
    end
  end

  # Optional: custom ad schedule. Omitting ad_schedule criteria defaults to
  # 24/7 delivery; this sample criterion restricts delivery to Mondays
  # 09:00-17:00.
  schedule_op = client.operation.mutate do |m|
    m.campaign_criterion_operation = client.operation.create_resource.campaign_criterion do |cc|
      cc.campaign = campaign_rn
      cc.ad_schedule = client.resource.ad_schedule_info do |sched|
        sched.day_of_week = :MONDAY
        sched.start_hour = 9
        sched.start_minute = :ZERO
        sched.end_hour = 17
        sched.end_minute = :ZERO
      end
    end
  end

  [language_op, location_op, schedule_op]
end

def build_location_asset_set_operations(
  client,
  customer_id,
  campaign_rn,
  asset_set_rn,
  location_sync_asset_set_id,
  location_asset_id
)
  asset_set_op = client.operation.mutate do |m|
    m.asset_set_operation = client.operation.create_resource.asset_set do |as|
      as.resource_name = asset_set_rn
      as.name = "Local Services Location Group #{SecureRandom.uuid}"
      as.type = :STATIC_LOCATION_GROUP
      as.location_group_parent_asset_set_id = location_sync_asset_set_id
    end
  end

  asset_set_asset_op = client.operation.mutate do |m|
    m.asset_set_asset_operation = client.operation.create_resource.asset_set_asset do |asa|
      asa.asset_set = asset_set_rn
      asa.asset = client.path.asset(customer_id, location_asset_id)
    end
  end

  campaign_asset_set_op = client.operation.mutate do |m|
    m.campaign_asset_set_operation = client.operation.create_resource.campaign_asset_set do |cas|
      cas.campaign = campaign_rn
      cas.asset_set = asset_set_rn
    end
  end

  [asset_set_op, asset_set_asset_op, campaign_asset_set_op]
end

def build_asset_group_operation(client, campaign_rn, asset_group_rn, category_id, callout_id)
  client.operation.mutate do |m|
    m.asset_group_operation = client.operation.create_resource.asset_group do |ag|
      ag.resource_name = asset_group_rn
      ag.campaign = campaign_rn
      ag.name = "Local Services Asset Group #{SecureRandom.uuid}"
      ag.status = :ENABLED
      ag.google_local_services_info = client.resource.google_local_services_info do |gls|
        gls.category_id = category_id
        unless callout_id.to_s.empty?
          gls.callouts << client.resource.local_services_callout do |callout|
            callout.callout_id = callout_id
          end
        end
      end
    end
  end
end

def build_asset_group_signal_operation(client, asset_group_rn, service_id)
  client.operation.mutate do |m|
    m.asset_group_signal_operation = client.operation.create_resource.asset_group_signal do |ags|
      ags.asset_group = asset_group_rn
      ags.local_services_id = client.resource.local_service_id_info do |lsi|
        lsi.service_id = service_id
      end
    end
  end
end

def print_mutate_results(operation_responses)
  result_fields = %i[
    campaign_budget_result
    campaign_result
    campaign_criterion_result
    asset_set_result
    asset_set_asset_result
    campaign_asset_set_result
    asset_group_result
    asset_group_signal_result
  ]

  operation_responses.each do |op_response|
    result_fields.each do |field|
      result = op_response.public_send(field)
      next unless result && !result.resource_name.to_s.empty?

      puts "  - #{field}: #{result.resource_name}"
      break
    end
  end
end
# [END add_local_services_pmax_campaign]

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
  options[:listing_id] = 'INSERT_GBP_LISTING_ID_HERE'
  options[:location_asset_id] = 'INSERT_LOCATION_ASSET_ID_HERE'
  options[:location_sync_asset_set_id] = 'INSERT_LOCATION_SYNC_ASSET_SET_ID_HERE'
  options[:service_area_geo_id] = GLS_DEFAULT_SERVICE_AREA_GEO_ID
  options[:category_id] = nil
  options[:service_id] = nil
  options[:phone_number] = nil
  options[:founding_year] = nil

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-l', '--listing-id LISTING-ID', String,
      'Google Business Profile listing ID linked to the account.') do |v|
      options[:listing_id] = v
    end

    opts.on('-a', '--location-asset-id ASSET-ID', String,
      'Synced LOCATION Asset ID matching the Business Profile listing.') do |v|
      options[:location_asset_id] = v
    end

    opts.on('-s', '--location-sync-asset-set-id ASSET-SET-ID', String,
      'Parent LOCATION_SYNC AssetSet ID in the account.') do |v|
      options[:location_sync_asset_set_id] = v
    end

    opts.on('-g', '--service-area-geo-id GEO-ID', String,
      'Sub-national US geo target constant ID (defaults to 1014221).') do |v|
      options[:service_area_geo_id] = v
    end

    opts.on('-k', '--category-id CATEGORY-ID', String,
      'Optional Local Services category ID (e.g., xcat:service_area_business_plumber).') do |v|
      options[:category_id] = v
    end

    opts.on('-j', '--service-id SERVICE-ID', String,
      'Optional Local Services job type service ID (e.g., install_faucet).') do |v|
      options[:service_id] = v
    end

    opts.on('-p', '--phone-number PHONE-NUMBER', String,
      'Optional E.164 US phone number (e.g., +18005550100) for ad calls.') do |v|
      options[:phone_number] = v
    end

    opts.on('-f', '--founding-year YEAR', String,
      'Optional business establishment year (e.g., 1998) for the trust badge.') do |v|
      options[:founding_year] = v
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id listing_id location_asset_id location_sync_asset_set_id].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    add_local_services_pmax_campaign(
      options.fetch(:customer_id),
      options.fetch(:listing_id),
      options.fetch(:location_asset_id),
      options.fetch(:location_sync_asset_set_id),
      options[:service_area_geo_id],
      options[:category_id],
      options[:service_id],
      options[:phone_number],
      options[:founding_year],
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
