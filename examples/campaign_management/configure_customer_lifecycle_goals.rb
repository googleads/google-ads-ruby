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
# attaches campaign-level configurations using CampaignGoalConfigService.
#
# Prerequisites:
# - An account can have at most one Goal per lifecycle goal type, and
#   GoalService does not support removing goals. Re-running creation on an
#   account that already has a goal of that type fails with
#   GoalError.*_GOAL_ALREADY_EXISTS; query existing goals with GoogleAdsService
#   and update them instead.
# - Pass a Performance Max or Shopping campaign ID when enabling
#   --configure-retention-goal or --configure-loyalty-goal. Loyalty member
#   benefits in PLAs are not supported on Search campaigns, and Customer
#   Retention requires Customer Match user list eligibility.
# - If your account uses cross-account conversion tracking, configure
#   account-level Goal resources in the conversion manager account while
#   keeping CampaignGoalConfig resources in the client advertising account.
#   This example targets a single --customer-id for both services.

require 'optparse'
require 'google/ads/google_ads'

def configure_customer_lifecycle_goals(
  customer_id,
  campaign_id,
  configure_retention_goal = false,
  configure_loyalty_goal = false
)
  cleaned_customer_id = customer_id.to_s.strip.tr('-', '')
  cleaned_campaign_id = campaign_id.to_s.strip
  unless /\A\d{1,10}\z/.match?(cleaned_customer_id)
    raise ArgumentError, "Invalid customer_id '#{customer_id}': expected digits (with optional hyphens)."
  end
  unless /\A\d+\z/.match?(cleaned_campaign_id)
    raise ArgumentError, "Invalid campaign_id '#{campaign_id}': expected a positive integer."
  end

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  campaign_resource_name = client.path.campaign(
    customer_id: cleaned_customer_id,
    campaign_id: cleaned_campaign_id,
  )

  # Note: Each helper below calls client.service.* and sends a single operation
  # so the [START]/[END] snippets remain self-contained. In production code,
  # cache goal_service = client.service.goal and
  # campaign_goal_config_service = client.service.campaign_goal_config across
  # requests to avoid repeated channel/token setup, and batch independent
  # operations into a single mutate call.
  nca_goal_resource_name = create_nca_goal(client, cleaned_customer_id)
  update_nca_goal(client, cleaned_customer_id, nca_goal_resource_name)
  create_campaign_nca_config(
    client,
    cleaned_customer_id,
    nca_goal_resource_name,
    campaign_resource_name,
  )

  if configure_retention_goal
    retention_goal_resource_name = create_retention_goal(client, cleaned_customer_id)
    create_campaign_retention_config(
      client,
      cleaned_customer_id,
      retention_goal_resource_name,
      campaign_resource_name,
    )
  end

  if configure_loyalty_goal
    loyalty_goal_resource_name = create_loyalty_retention_goal(client, cleaned_customer_id)
    create_campaign_loyalty_retention_config(
      client,
      cleaned_customer_id,
      loyalty_goal_resource_name,
      campaign_resource_name,
    )
  end
end

# [START create_nca_goal]
def create_nca_goal(client, customer_id)
  # Do not set goal.goal_type; it is output-only and inferred from
  # new_customer_acquisition_goal_settings.
  operation = client.operation.create_resource.goal do |goal|
    goal.new_customer_acquisition_goal_settings =
      client.resource.new_customer_acquisition_goal do |nca|
        nca.value_settings =
          client.resource.customer_lifecycle_optimization_value_settings do |vs|
            vs.additional_value = 50.0
            # High lifetime value must be greater than additional_value.
            vs.additional_high_lifetime_value = 100.0
          end
      end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  goal_resource_name = response.results.first.resource_name
  puts "Created New Customer Acquisition goal: '#{goal_resource_name}'."
  goal_resource_name
end
# [END create_nca_goal]

# [START update_nca_goal]
def update_nca_goal(client, customer_id, goal_resource_name)
  operation = client.operation.update_resource.goal(goal_resource_name) do |goal|
    goal.new_customer_acquisition_goal_settings =
      client.resource.new_customer_acquisition_goal do |nca|
        nca.value_settings =
          client.resource.customer_lifecycle_optimization_value_settings do |vs|
            vs.additional_value = 55.0
            vs.additional_high_lifetime_value = 110.0
          end
      end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  puts "Updated New Customer Acquisition goal: '#{response.results.first.resource_name}'."
end
# [END update_nca_goal]

# [START create_retention_goal]
def create_retention_goal(client, customer_id)
  # Do not set goal.goal_type; it is output-only and inferred from
  # retention_goal_settings.
  operation = client.operation.create_resource.goal do |goal|
    goal.retention_goal_settings =
      client.resource.retention_goal do |rg|
        rg.value_settings =
          client.resource.customer_lifecycle_optimization_value_settings do |vs|
            vs.additional_value = 50.0
            # High lifetime value must be greater than additional_value.
            vs.additional_high_lifetime_value = 100.0
          end
      end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  goal_resource_name = response.results.first.resource_name
  puts "Created Customer Retention goal: '#{goal_resource_name}'."
  goal_resource_name
end
# [END create_retention_goal]

# [START create_loyalty_retention_goal]
def create_loyalty_retention_goal(client, customer_id)
  # Do not set goal.goal_type; it is output-only and inferred from
  # loyalty_retention_goal_settings.
  operation = client.operation.create_resource.goal do |goal|
    goal.loyalty_retention_goal_settings =
      client.resource.loyalty_retention_goal do |lr|
        lr.value_settings =
          client.resource.customer_lifecycle_optimization_value_settings do |vs|
            vs.value_multiplier = 1.5
          end
      end
  end

  response = client.service.goal.mutate_goals(
    customer_id: customer_id,
    operations: [operation],
  )
  goal_resource_name = response.results.first.resource_name
  puts "Created Loyalty Retention goal: '#{goal_resource_name}'."
  goal_resource_name
end
# [END create_loyalty_retention_goal]

# [START create_campaign_nca_config]
def create_campaign_nca_config(
  client,
  customer_id,
  goal_resource_name,
  campaign_resource_name
)
  operation = client.operation.create_resource.campaign_goal_config do |cfg|
    cfg.campaign = campaign_resource_name
    cfg.goal = goal_resource_name
    cfg.campaign_new_customer_acquisition_settings =
      client.resource.campaign_new_customer_acquisition_goal_settings do |settings|
        # Set the target option to target both new and existing customers.
        settings.target_option = :TARGET_ALL
        # Optionally override value settings. Set only additional_value so this
        # configuration works across all eligible campaign types.
        settings.value_settings_override =
          client.resource.customer_lifecycle_optimization_value_settings do |vs|
            vs.additional_value = 60.0
          end
      end
  end

  response = client.service.campaign_goal_config.mutate_campaign_goal_configs(
    customer_id: customer_id,
    operations: [operation],
  )
  puts "Created campaign NCA goal config: '#{response.results.first.resource_name}'."
end
# [END create_campaign_nca_config]

# [START create_campaign_retention_config]
def create_campaign_retention_config(
  client,
  customer_id,
  goal_resource_name,
  campaign_resource_name
)
  operation = client.operation.create_resource.campaign_goal_config do |cfg|
    cfg.campaign = campaign_resource_name
    cfg.goal = goal_resource_name
    cfg.campaign_retention_settings =
      client.resource.campaign_retention_goal_settings do |settings|
        # Defaults to :TARGET_ALL. Setting :TARGET_SPECIFIC (retention-only
        # mode) requires allowlist access, disallows value overrides, and cannot
        # be combined with NCA or Loyalty Retention value configs on the same
        # campaign.
        settings.target_option = :TARGET_ALL
      end
  end

  response = client.service.campaign_goal_config.mutate_campaign_goal_configs(
    customer_id: customer_id,
    operations: [operation],
  )
  puts "Created campaign retention goal config: '#{response.results.first.resource_name}'."
end
# [END create_campaign_retention_config]

# [START create_campaign_loyalty_retention_config]
def create_campaign_loyalty_retention_config(
  client,
  customer_id,
  goal_resource_name,
  campaign_resource_name
)
  operation = client.operation.create_resource.campaign_goal_config do |cfg|
    cfg.campaign = campaign_resource_name
    cfg.goal = goal_resource_name
    cfg.campaign_loyalty_retention_settings =
      client.resource.campaign_loyalty_retention_goal_settings do |settings|
        # Enable bid adjustments and targeted loyalty benefits in PLAs.
        # Note: show_targeted_loyalty_member_benefits_in_pla is supported for
        # Performance Max and Shopping campaigns, not Search campaigns.
        settings.enable_bid_adjustments_for_loyalty_members = true
        settings.show_targeted_loyalty_member_benefits_in_pla = true
      end
  end

  response = client.service.campaign_goal_config.mutate_campaign_goal_configs(
    customer_id: customer_id,
    operations: [operation],
  )
  puts 'Created campaign loyalty retention goal config: ' \
    "'#{response.results.first.resource_name}'."
end
# [END create_campaign_loyalty_retention_config]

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
  options[:configure_retention_goal] = false
  options[:configure_loyalty_goal] = false

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-c', '--campaign-id CAMPAIGN-ID', String,
      'The ID of a supported campaign (for example, Performance Max or Shopping) ' \
      'to attach the lifecycle goal configuration to.') do |v|
      options[:campaign_id] = v
    end

    opts.on('-r', '--configure-retention-goal',
      'Also configure a Customer Retention goal and campaign config.') do
      options[:configure_retention_goal] = true
    end

    opts.on('-l', '--configure-loyalty-goal',
      'Also configure a Loyalty Retention goal and campaign config ' \
      '(requires a Performance Max or Shopping campaign for PLA benefits).') do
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
      options[:configure_retention_goal],
      options[:configure_loyalty_goal],
    )
  rescue ArgumentError => e
    $stderr.puts e.message
    $stderr.puts opt_parser
    exit 1
  rescue Google::Ads::GoogleAds::Errors::GoogleAdsError => e
    if e.failure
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
          next if v == :UNSPECIFIED || v.nil?

          $stderr.printf("\tType: %s\n\tCode: %s\n", k, v)
        end
      end
    end
    raise
  end
end
