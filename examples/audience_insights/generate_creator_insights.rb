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
# This example demonstrates how to discover YouTube creators and trending
# content topics using ContentCreatorInsightsService, including boolean
# audience combinations, optional sub-country location filtering, channel
# handle lookups, local creator discovery, and brand sentiment data.
#
# Note: ContentCreatorInsightsService is in beta and available to allowlisted
# accounts. Use AudienceInsightsService.ListAudienceInsightsAttributes to
# look up valid Knowledge Graph machine IDs and entity capabilities.

require 'optparse'
require 'google/ads/google_ads'

# [START generate_creator_insights]
# Skin care (/g/122_gf1z) and Hair care (/m/07hsg5).
DEFAULT_AUDIENCE_TOPIC_ENTITY_IDS = %w[/g/122_gf1z /m/07hsg5].freeze

def generate_creator_insights(
  customer_id,
  insights_group,
  topic_entity_id = '/m/014trl', # Cosmetics Knowledge Graph machine ID
  location_id = '2840', # United States
  channel_handle = nil,
  sub_country_location_id = nil,
  brand_entity_id = nil
)
  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.strip.tr('-', '')
  cleaned_topic_id = topic_entity_id.to_s.strip
  cleaned_brand_id = brand_entity_id.to_s.strip
  service = client.service.content_creator_insights

  discover_creators_by_attributes(
    client,
    service,
    cleaned_customer_id,
    insights_group,
    cleaned_topic_id,
    location_id,
    sub_country_location_id,
  )

  discover_creators_by_topic(
    client,
    service,
    cleaned_customer_id,
    insights_group,
    cleaned_topic_id,
    location_id,
  )

  unless channel_handle.to_s.strip.empty?
    fetch_creators_by_channel_handle(
      client,
      service,
      cleaned_customer_id,
      insights_group,
      channel_handle,
      location_id,
    )
  end

  fetch_trending_topic_insights(
    client,
    service,
    cleaned_customer_id,
    insights_group,
    cleaned_topic_id,
    location_id,
    supplemental_data: [:LOCAL_CREATOR_DATA],
  )

  # BRAND_SENTIMENT_DATA is populated only for Knowledge Graph entities with the
  # Brand capability, so request it separately from topic_entity_id (which must
  # also satisfy CREATOR_ATTRIBUTE for discover_creators_by_attributes).
  unless cleaned_brand_id.empty?
    fetch_trending_topic_insights(
      client,
      service,
      cleaned_customer_id,
      insights_group,
      cleaned_brand_id,
      location_id,
      supplemental_data: [:BRAND_SENTIMENT_DATA],
    )
  end
end

def discover_creators_by_attributes(
  client,
  service,
  customer_id,
  insights_group,
  topic_entity_id,
  location_id,
  sub_country_location_id = nil
)
  country_location = build_location_info(client, location_id)

  # Combine demographic filters with AND-of-ORs Knowledge Graph topic groups.
  search_attributes = client.resource.search_attributes do |sa|
    sa.audience_attributes << client.resource.audience_insights_attribute do |attr|
      attr.age_range = client.resource.age_range_info do |age|
        age.type = :AGE_RANGE_25_34
      end
    end
    sa.audience_attributes << client.resource.audience_insights_attribute do |attr|
      attr.gender = client.resource.gender_info do |gender|
        gender.type = :FEMALE
      end
    end

    # Group 1 (OR): Skin care (/g/122_gf1z) OR Hair care (/m/07hsg5).
    # Exclude topic_entity_id so attributes remain unique across groups.
    group1_ids = DEFAULT_AUDIENCE_TOPIC_ENTITY_IDS.reject { |kg_id| kg_id == topic_entity_id }
    unless group1_ids.empty?
      sa.audience_combinations << client.resource.insights_audience_attribute_group do |group|
        group1_ids.each do |kg_id|
          group.attributes << build_entity_attribute(client, kg_id)
        end
      end
    end

    # Group 2 (AND with Group 1): Primary topic entity.
    sa.audience_combinations << client.resource.insights_audience_attribute_group do |group|
      group.attributes << build_entity_attribute(client, topic_entity_id)
    end

    sa.creator_attributes << build_entity_attribute(client, topic_entity_id)
  end

  request_args = {
    customer_id: customer_id,
    customer_insights_group: insights_group,
    country_locations: [country_location],
    search_attributes: search_attributes,
  }

  # sub_country_locations is supported with search_attributes (and cannot be
  # combined with LOCAL_CREATOR_DATA).
  cleaned_sub_location = sub_country_location_id.to_s.strip
  unless cleaned_sub_location.empty?
    request_args[:sub_country_locations] = [build_location_info(client, cleaned_sub_location)]
  end

  response = service.generate_creator_insights(**request_args)

  puts "Attribute-matched creators (#{response.creator_insights.size}):"
  print_creator_list(response.creator_insights)
end

def discover_creators_by_topic(
  client,
  service,
  customer_id,
  insights_group,
  topic_entity_id,
  location_id
)
  country_location = build_location_info(client, location_id)
  search_topics = build_search_topics(client, [topic_entity_id])

  # Request LOCAL_CREATOR_DATA alongside topic search (requires a single
  # country location and no sub_country_locations).
  response = service.generate_creator_insights(
    customer_id: customer_id,
    customer_insights_group: insights_group,
    country_locations: [country_location],
    search_topics: search_topics,
    supplemental_data: [:LOCAL_CREATOR_DATA],
  )

  puts "Topic creators (#{response.creator_insights.size}):"
  print_creator_list(response.creator_insights)

  puts "Consenting local creators (#{response.local_creator_insights.size}):"
  print_creator_list(response.local_creator_insights)
end

def fetch_creators_by_channel_handle(
  client,
  service,
  customer_id,
  insights_group,
  channel_handle,
  location_id
)
  cleaned_handle = channel_handle.to_s.strip
  normalized_handle = cleaned_handle.start_with?('@') ? cleaned_handle : "@#{cleaned_handle}"
  search_channels = client.resource.you_tube_channels do |channels|
    channels.youtube_channel_handles << normalized_handle
  end

  response = service.generate_creator_insights(
    customer_id: customer_id,
    customer_insights_group: insights_group,
    country_locations: [build_location_info(client, location_id)],
    search_channels: search_channels,
  )

  puts "Channel insights for '#{normalized_handle}':"
  print_creator_list(response.creator_insights)
end

def fetch_trending_topic_insights(
  client,
  service,
  customer_id,
  insights_group,
  topic_entity_id,
  location_id,
  supplemental_data: [:LOCAL_CREATOR_DATA]
)
  response = service.generate_trending_insights(
    customer_id: customer_id,
    customer_insights_group: insights_group,
    country_location: build_location_info(client, location_id),
    search_topics: build_search_topics(client, [topic_entity_id]),
    supplemental_data: supplemental_data,
  )

  puts "Trending topic insights (#{response.trend_insights.size}):"
  response.trend_insights.each do |insight|
    topic_name = insight.trend_attribute&.display_name || topic_entity_id
    metrics = insight.trend_metrics
    change_pct = ((metrics&.trend_change_percent || 0.0) * 100).round(1)
    puts "  - Topic: '#{topic_name}' | Trend: #{insight.trend} " \
      "(#{change_pct}% change, views: #{metrics&.views_count || 0}) | " \
      "Related creators: #{insight.related_creators.size}, " \
      "Local creators: #{insight.related_local_creators.size}"

    insight.brand_sentiment_insights.each do |sentiment|
      if sentiment.has_insufficient_data
        puts "    Brand sentiment (#{sentiment.month}): insufficient data"
        next
      end

      shares = sentiment.sentiment_distributions.map do |dist|
        "#{dist.sentiment}=#{(dist.sentiment_share * 100).round(1)}%"
      end
      puts "    Brand sentiment (#{sentiment.month}): #{shares.join(', ')}"
    end
  end
end

def build_location_info(client, location_id)
  client.resource.location_info do |loc|
    loc.geo_target_constant = client.path.geo_target_constant(location_id.to_s.strip)
  end
end

def build_entity_attribute(client, knowledge_graph_machine_id)
  client.resource.audience_insights_attribute do |attr|
    attr.entity = client.resource.audience_insights_entity do |entity|
      entity.knowledge_graph_machine_id = knowledge_graph_machine_id
    end
  end
end

def build_search_topics(client, entity_ids)
  client.resource.search_topics do |topics|
    entity_ids.each do |kg_id|
      topics.entities << client.resource.audience_insights_entity do |entity|
        entity.knowledge_graph_machine_id = kg_id
      end
    end
  end
end

def print_creator_list(creators)
  creators.first(5).each do |creator|
    creator.creator_channels.each do |channel|
      metrics = channel.channel_metrics
      partnerships_eligible = metrics&.partnership_opportunities&.include?(:CREATOR_PARTNERSHIPS)
      puts "  - #{creator.creator_name} (#{channel.handle}): " \
        "subscribers=#{metrics&.subscriber_count || 0}, " \
        "views=#{metrics&.views_count || 0}, " \
        "partnerships_eligible=#{partnerships_eligible ? 'yes' : 'no'}"
    end
  end
end
# [END generate_creator_insights]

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
  options[:insights_group] = 'INSERT_INSIGHTS_GROUP_NAME_HERE'
  options[:topic_entity_id] = '/m/014trl'
  options[:location_id] = '2840'
  options[:channel_handle] = nil
  options[:sub_country_location_id] = nil
  options[:brand_entity_id] = nil

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-g', '--insights-group GROUP-NAME', String,
      'User-defined name identifying the customer or brand being planned for.') do |v|
      options[:insights_group] = v
    end

    opts.on('-t', '--topic-entity-id KG-ID', String,
      'Knowledge Graph machine ID with creator/topic capabilities ' \
      '(defaults to /m/014trl).') do |v|
      options[:topic_entity_id] = v
    end

    opts.on('-L', '--location-id LOCATION-ID', String,
      'Country geo target constant ID (defaults to 2840 for United States).') do |v|
      options[:location_id] = v
    end

    opts.on('-s', '--sub-country-location-id SUB-LOCATION-ID', String,
      'Optional sub-country geo target constant ID for attribute discovery.') do |v|
      options[:sub_country_location_id] = v
    end

    opts.on('-H', '--channel-handle HANDLE', String,
      'Optional YouTube channel handle (e.g., @youtubecreators) to inspect.') do |v|
      options[:channel_handle] = v
    end

    opts.on('-b', '--brand-entity-id KG-ID', String,
      'Optional Knowledge Graph machine ID with Brand capability for brand sentiment.') do |v|
      options[:brand_entity_id] = v
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  missing = %i[customer_id insights_group].select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    generate_creator_insights(
      options.fetch(:customer_id),
      options.fetch(:insights_group),
      options[:topic_entity_id],
      options[:location_id],
      options[:channel_handle],
      options[:sub_country_location_id],
      options[:brand_entity_id],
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
