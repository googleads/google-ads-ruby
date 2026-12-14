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
# This example configures account-level customer lifecycle goals (New Customer
# Acquisition, Customer Retention, and Loyalty Retention) using GoalService and
# attaches a campaign-level override configuration using
# CampaignGoalConfigService.
#
# Note: If your account uses cross-account conversion tracking, configure
# account-level Goal resources in the conversion manager account while keeping
# CampaignGoalConfig resources in the client advertising account.

require 'optparse'
require 'google/ads/google_ads'

# [START configure_customer_lifecycle_goals]
LIFECYCLE_NCA_ADDITIONAL_VALUE = 50.0
LIFECYCLE_NCA_HIGH_LTV_VALUE = 100.0
LIFECYCLE_CAMPAIGN_NCA_OVERRIDE_VALUE = 60.0
LIFECYCLE_RETENTION_ADDITIONAL_VALUE = 40.0
LIFECYCLE_RETENTION_HIGH_LTV_VALUE = 80.0
LIFECYCLE_LOYALTY_MULTIPLIER = 1.5

def configure_customer_lifecycle_goals(
  customer_id,
  campaign_id,
  configure_loyalty_goal = false,
  configure_retention_goal = false
)
  cleaned_campaign_id = Integer(campaign_id.to_s.strip, 10).to_s

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.tr('-', '')

  nca_goal_resource_name = upsert_new_customer_acquisition_goal(
    client,
    cleaned_customer_id,
  )

  if configure_retention_goal
    upsert_customer_retention_goal(client, cleaned_customer_id)
  end

  if configure_loyalty_goal
    upsert_loyalty_retention_goal(client, cleaned_customer_id)
  end

  upsert_campaign_nca_goal_config(
    client,
    cleaned_customer_id,
    cleaned_campaign_id,
    nca_goal_resource_name,
  )
end

def upsert_new_customer_acquisition_goal(client, customer_id)
  existing_resource_name = find_existing_goal_resource_name(
    client,
    customer_id,
    'NEW_CUSTOMER_ACQUISITION',
  )

  nca_settings = build_nca_goal_settings(
    client,
    LIFECYCLE_NCA_ADDITIONAL_VALUE,
    LIFECYCLE_NCA_HIGH_LTV_VALUE,
  )

  operation = if existing_resource_name
    client.operation.update_resource.goal(existing_resource_name) do |goal|
      goal.new_customer_acquisition_goal_settings = nca_settings
    end
  else
    client.operation.create_resource.goal do |goal|
      goal.goal_type = :NEW_CUSTOMER_ACQUISITION
      goal.new_customer_acquisition_goal_settings = nca_settings
    end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  goal_resource_name = response.results.first.resource_name
  action = existing_resource_name ? 'Updated' : 'Created'
  puts "#{action} New Customer Acquisition goal: '#{goal_resource_name}'"
  goal_resource_name
end

def upsert_customer_retention_goal(client, customer_id)
  existing_resource_name = find_existing_goal_resource_name(
    client,
    customer_id,
    'CUSTOMER_RETENTION',
  )

  retention_settings = client.resource.retention_goal do |rg|
    rg.value_settings =
      client.resource.customer_lifecycle_optimization_value_settings do |vs|
        vs.additional_value = LIFECYCLE_RETENTION_ADDITIONAL_VALUE
        vs.additional_high_lifetime_value = LIFECYCLE_RETENTION_HIGH_LTV_VALUE
      end
  end

  operation = if existing_resource_name
    client.operation.update_resource.goal(existing_resource_name) do |goal|
      goal.retention_goal_settings = retention_settings
    end
  else
    client.operation.create_resource.goal do |goal|
      goal.goal_type = :CUSTOMER_RETENTION
      goal.retention_goal_settings = retention_settings
    end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  action = existing_resource_name ? 'Updated' : 'Created'
  puts "#{action} Customer Retention goal: '#{response.results.first.resource_name}'"
end

def upsert_loyalty_retention_goal(client, customer_id)
  existing_resource_name = find_existing_goal_resource_name(
    client,
    customer_id,
    'LOYALTY_RETENTION',
  )

  loyalty_settings = client.resource.loyalty_retention_goal do |lr|
    lr.value_settings =
      client.resource.customer_lifecycle_optimization_value_settings do |vs|
        vs.value_multiplier = LIFECYCLE_LOYALTY_MULTIPLIER
      end
  end

  operation = if existing_resource_name
    client.operation.update_resource.goal(existing_resource_name) do |goal|
      goal.loyalty_retention_goal_settings = loyalty_settings
    end
  else
    client.operation.create_resource.goal do |goal|
      goal.goal_type = :LOYALTY_RETENTION
      goal.loyalty_retention_goal_settings = loyalty_settings
    end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  action = existing_resource_name ? 'Updated' : 'Created'
  puts "#{action} Loyalty Retention goal: '#{response.results.first.resource_name}'"
end

def upsert_campaign_nca_goal_config(
  client,
  customer_id,
  campaign_id,
  goal_resource_name
)
  campaign_resource_name = client.path.campaign(customer_id, campaign_id)
  existing_config_rn = find_existing_campaign_goal_config(
    client,
    customer_id,
    campaign_resource_name,
    goal_resource_name,
  )

  # Set only additional_value on the campaign override so this configuration
  # works across all eligible campaign types (campaign-level
  # additional_high_lifetime_value overrides are supported only on Performance
  # Max campaigns).
  campaign_nca_settings =
    client.resource.campaign_new_customer_acquisition_goal_settings do |settings|
      settings.target_option = :TARGET_ALL
      settings.value_settings_override =
        client.resource.customer_lifecycle_optimization_value_settings do |vs|
          vs.additional_value = LIFECYCLE_CAMPAIGN_NCA_OVERRIDE_VALUE
        end
    end

  operation = if existing_config_rn
    client.operation.update_resource.campaign_goal_config(existing_config_rn) do |cfg|
      cfg.campaign_new_customer_acquisition_settings = campaign_nca_settings
    end
  else
    client.operation.create_resource.campaign_goal_config do |cfg|
      cfg.campaign = campaign_resource_name
      cfg.goal = goal_resource_name
      cfg.campaign_new_customer_acquisition_settings = campaign_nca_settings
    end
  end

  response = client.service.campaign_goal_config.mutate_campaign_goal_configs(
    customer_id: customer_id,
    operations: [operation],
  )
  action = existing_config_rn ? 'Updated' : 'Created'
  puts "#{action} campaign lifecycle goal config: " \
    "'#{response.results.first.resource_name}'"
end

def build_nca_goal_settings(client, additional_value, high_ltv_value)
  client.resource.new_customer_acquisition_goal do |nca|
    nca.value_settings =
      client.resource.customer_lifecycle_optimization_value_settings do |vs|
        vs.additional_value = additional_value
        # High lifetime value must be greater than additional_value.
        vs.additional_high_lifetime_value = high_ltv_value
      end
  end
end

def find_existing_goal_resource_name(client, customer_id, goal_type)
  query = <<~QUERY
    SELECT
      goal.resource_name
    FROM goal
    WHERE goal.goal_type = '#{goal_type}'
    LIMIT 1
  QUERY

  response = client.service.google_ads.search(
    customer_id: customer_id,
    query: query,
  )
  response.first&.goal&.resource_name
end

def find_existing_campaign_goal_config(
  client,
  customer_id,
  campaign_resource_name,
  goal_resource_name
)
  query = <<~QUERY
    SELECT
      campaign_goal_config.resource_name
    FROM campaign_goal_config
    WHERE
      campaign_goal_config.campaign = '#{campaign_resource_name}'
      AND campaign_goal_config.goal = '#{goal_resource_name}'
    LIMIT 1
  QUERY

  response = client.service.google_ads.search(
    customer_id: customer_id,
    query: query,
  )
  response.first&.campaign_goal_config&.resource_name
end
# [END configure_customer_lifecycle_goals]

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
  options[:campaign_id] = 'INSERT_CAMPAIGN_ID_HERE'
  options[:configure_loyalty_goal] = false
  options[:configure_retention_goal] = false

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-c', '--campaign-id CAMPAIGN-ID', String,
      'The campaign ID to attach the lifecycle goal configuration to.') do |v|
      options[:campaign_id] = v
    end

    opts.on('-r', '--configure-retention-goal',
      'Also configure an account-level Customer Retention goal.') do
      options[:configure_retention_goal] = true
    end

    opts.on('-l', '--configure-loyalty-goal',
      'Also configure an account-level Loyalty Retention goal.') do
      options[:configure_loyalty_goal] = true
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id campaign_id].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    configure_customer_lifecycle_goals(
      options.fetch(:customer_id),
      options.fetch(:campaign_id),
      options[:configure_loyalty_goal],
      options[:configure_retention_goal],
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
