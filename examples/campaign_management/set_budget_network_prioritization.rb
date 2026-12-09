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
# This example configures waterfall network channel prioritization and
# secondary-tier budget caps both at the account default level (via
# CustomerBudgetNetworkSettingService) and on a specific CampaignBudget.
#
# Cap percentages are expressed in milli-percent units (1_000 = 1%,
# 100_000 = 100%, and 0 = 0% opt-out).

require 'optparse'
require 'securerandom'
require 'google/ads/google_ads'

# [START set_budget_network_prioritization]
def set_budget_network_prioritization(customer_id, campaign_budget_id = nil)
  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.tr('-', '')

  upsert_customer_budget_network_defaults(client, cleaned_customer_id)
  budget_resource_name = configure_campaign_budget_network_settings(
    client,
    cleaned_customer_id,
    campaign_budget_id,
  )
  inspect_budget_network_eligibility(client, cleaned_customer_id, budget_resource_name)
end

def upsert_customer_budget_network_defaults(client, customer_id)
  existing_customer_setting = fetch_customer_budget_network_setting(client, customer_id)
  exists = !existing_customer_setting.nil?
  existing_settings = existing_customer_setting&.budget_network_settings&.settings || []

  # Default account-level Search budget allocation: prioritize Google Owned &
  # Operated properties in TIER1, and place Search Partners (20% cap) and
  # Google Display Network (10% cap) in TIER2.
  default_network_settings = build_search_budget_network_settings(
    client,
    search_partner_cap_millis: 20_000,
    google_display_cap_millis: 10_000,
    existing_settings: existing_settings,
  )

  # Do not set resource_name on CREATE; supply singleton_rn only on UPDATE.
  operation = if exists
    singleton_rn = client.path.customer_budget_network_setting(customer_id)
    client.operation.update_resource.customer_budget_network_setting(singleton_rn) do |setting|
      setting.budget_network_settings = default_network_settings
    end
  else
    client.operation.create_resource.customer_budget_network_setting do |setting|
      setting.budget_network_settings = default_network_settings
    end
  end

  response =
    client.service.customer_budget_network_setting.mutate_customer_budget_network_setting(
      customer_id: customer_id,
      operation: operation,
    )
  action = exists ? 'Updated' : 'Created'
  puts "#{action} customer budget network defaults: '#{response.result.resource_name}'"
end

def configure_campaign_budget_network_settings(client, customer_id, campaign_budget_id)
  # Override the customer defaults on a specific campaign budget with tighter
  # secondary-channel caps (15% Search Partners, 0% Display opt-out).
  cleaned_budget_id = campaign_budget_id.to_s.strip
  operation = if cleaned_budget_id.empty?
    override_network_settings = build_search_budget_network_settings(
      client,
      search_partner_cap_millis: 15_000,
      google_display_cap_millis: 0,
    )
    client.operation.create_resource.campaign_budget do |budget|
      budget.name = "Waterfall Prioritized Budget #{SecureRandom.uuid}"
      budget.amount_micros = 50_000_000
      budget.delivery_method = :STANDARD
      budget.explicitly_shared = false
      budget.budget_network_settings = override_network_settings
    end
  else
    validated_budget_id = Integer(cleaned_budget_id, 10).to_s
    budget_rn = client.path.campaign_budget(customer_id, validated_budget_id)
    existing_settings = fetch_campaign_budget_network_settings(client, customer_id, budget_rn)
    override_network_settings = build_search_budget_network_settings(
      client,
      search_partner_cap_millis: 15_000,
      google_display_cap_millis: 0,
      existing_settings: existing_settings,
    )
    client.operation.update_resource.campaign_budget(budget_rn) do |budget|
      budget.budget_network_settings = override_network_settings
    end
  end

  response = client.service.campaign_budget.mutate_campaign_budgets(
    customer_id: customer_id,
    operations: [operation],
  )
  resource_name = response.results.first.resource_name
  action = cleaned_budget_id.empty? ? 'Created' : 'Updated'
  puts "#{action} campaign budget with network prioritization: '#{resource_name}'"
  resource_name
end

def build_search_budget_network_settings(
  client,
  search_partner_cap_millis:,
  google_display_cap_millis:,
  existing_settings: []
)
  client.resource.budget_network_settings do |bns|
    # Updating budget_network_settings.settings replaces the entire repeated
    # list, so preserve existing non-SEARCH channel entries alongside SEARCH.
    existing_settings.each do |existing|
      next if existing.advertising_channel_type == :SEARCH

      bns.settings << existing
    end

    bns.settings << client.resource.budget_network_setting do |setting|
      setting.advertising_channel_type = :SEARCH

      setting.channel_priorities << client.resource.channel_priority_config do |tier1|
        tier1.priority_tier = :TIER1
        tier1.network_channels << :OWNED_AND_OPERATED
      end

      setting.channel_priorities << client.resource.channel_priority_config do |tier2|
        tier2.priority_tier = :TIER2
        tier2.network_channels.push(:SEARCH_PARTNER, :GOOGLE_DISPLAY)
      end

      setting.budget_caps << client.resource.budget_cap_config do |cap|
        cap.network_channel = :SEARCH_PARTNER
        cap.cap_percent_millis = search_partner_cap_millis
      end

      setting.budget_caps << client.resource.budget_cap_config do |cap|
        cap.network_channel = :GOOGLE_DISPLAY
        cap.cap_percent_millis = google_display_cap_millis
      end
    end
  end
end

def fetch_customer_budget_network_setting(client, customer_id)
  query = <<~QUERY
    SELECT
      customer_budget_network_setting.resource_name,
      customer_budget_network_setting.budget_network_settings.settings
    FROM customer_budget_network_setting
    LIMIT 1
  QUERY

  response = client.service.google_ads.search(
    customer_id: customer_id,
    query: query,
  )
  response.first&.customer_budget_network_setting
end

def fetch_campaign_budget_network_settings(client, customer_id, budget_resource_name)
  query = <<~QUERY
    SELECT
      campaign_budget.budget_network_settings.settings
    FROM campaign_budget
    WHERE campaign_budget.resource_name = '#{budget_resource_name}'
    LIMIT 1
  QUERY

  response = client.service.google_ads.search(
    customer_id: customer_id,
    query: query,
  )
  response.first&.campaign_budget&.budget_network_settings&.settings || []
end

def inspect_budget_network_eligibility(client, customer_id, budget_resource_name)
  query = <<~QUERY
    SELECT
      campaign_budget.resource_name,
      campaign_budget.budget_network_eligibility.eligible,
      campaign_budget.budget_network_eligibility.ineligible_reasons
    FROM campaign_budget
    WHERE campaign_budget.resource_name = '#{budget_resource_name}'
  QUERY

  response = client.service.google_ads.search(
    customer_id: customer_id,
    query: query,
  )
  row = response.first
  return unless row&.campaign_budget&.budget_network_eligibility

  eligibility = row.campaign_budget.budget_network_eligibility
  puts "Budget '#{budget_resource_name}' network prioritization eligible: " \
    "#{eligibility.eligible}"
  unless eligibility.ineligible_reasons.empty?
    puts "  Ineligibility reasons: #{eligibility.ineligible_reasons.to_a.join(', ')}"
  end
end
# [END set_budget_network_prioritization]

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
  options[:campaign_budget_id] = nil

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-b', '--campaign-budget-id BUDGET-ID', String,
      'Optional existing CampaignBudget ID to update (creates a new budget if omitted).') do |v|
      options[:campaign_budget_id] = v
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    set_budget_network_prioritization(
      options.fetch(:customer_id),
      options[:campaign_budget_id],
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
