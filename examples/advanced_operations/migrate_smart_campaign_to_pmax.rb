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
# This example converts an existing Smart campaign into a paused, incomplete
# Performance Max draft campaign using
# SmartCampaignSettingService.GeneratePMaxDraftCampaign.
#
# Creating new Smart campaigns via the Google Ads API is deprecated and
# blocked; use this workflow to migrate existing Smart campaigns to
# Performance Max, customize the generated placeholder assets, and then enable
# the Performance Max campaign.

require 'optparse'
require 'google/ads/google_ads'

# [START migrate_smart_campaign_to_pmax]
def migrate_smart_campaign_to_pmax(customer_id, smart_campaign_id, validate_only = false)
  parsed_campaign_id = Integer(smart_campaign_id.to_s.strip, 10)
  if parsed_campaign_id <= 0
    raise ArgumentError,
      "smart_campaign_id must be a positive integer, got '#{smart_campaign_id}'."
  end

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.tr('-', '')

  smart_campaign_setting_service = client.service.smart_campaign_setting
  setting_resource_name = client.path.smart_campaign_setting(
    cleaned_customer_id,
    parsed_campaign_id.to_s,
  )

  # Inspect the current status of the Smart campaign before migrating.
  status_response = smart_campaign_setting_service.get_smart_campaign_status(
    resource_name: setting_resource_name,
  )
  puts "Smart campaign setting '#{setting_resource_name}' current status: " \
    "#{status_response.smart_campaign_status}"
  if status_response.not_eligible_details
    puts '  Not eligible reason: ' \
      "#{status_response.not_eligible_details.not_eligible_reason}"
  end

  # Generate the paused Performance Max draft campaign (or run a dry-run
  # eligibility check when validate_only is true). Leave gbp_enabled and
  # image_enabled unset because setting them to true is not supported.
  response = smart_campaign_setting_service.generate_p_max_draft_campaign(
    resource_name: setting_resource_name,
    validate_only: validate_only,
  )

  if validate_only
    if response.validated_info.empty?
      puts 'Validation succeeded with no conversion warnings.'
    else
      puts "Validation info: #{response.validated_info}"
    end
    return
  end

  puts "Generated Performance Max draft campaign: '#{response.pmax_campaign}'"
  puts "  Linked campaign budget: '#{response.campaign_budget}'"
  puts "  Linked asset group: '#{response.asset_group}'"
  puts "  Linked draft assets (#{response.assets.size}):"
  response.assets.each do |asset_resource_name|
    puts "    - #{asset_resource_name}"
  end
  unless response.validated_info.empty?
    puts "  Conversion notes: #{response.validated_info}"
  end
  puts 'Review and replace placeholder assets on the draft AssetGroup before ' \
    'enabling the Performance Max campaign and pausing the Smart campaign.'
end
# [END migrate_smart_campaign_to_pmax]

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
  options[:smart_campaign_id] = 'INSERT_SMART_CAMPAIGN_ID_HERE'
  options[:validate_only] = false

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-c', '--campaign-id CAMPAIGN-ID', String,
      'The ID of the existing Smart campaign to convert.') do |v|
      options[:smart_campaign_id] = v
    end

    opts.on('-v', '--validate-only',
      'Only validate migration eligibility without creating draft resources.') do
      options[:validate_only] = true
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id smart_campaign_id].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    migrate_smart_campaign_to_pmax(
      options.fetch(:customer_id),
      options.fetch(:smart_campaign_id),
      options[:validate_only],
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
