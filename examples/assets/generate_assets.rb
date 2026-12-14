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
# This example demonstrates how to generate ad text copy and marketing images
# using AssetGenerationService (GenerateText and GenerateImages).
#
# Note: AssetGenerationService is in closed beta and is only available to
# allowlisted accounts. Requests from non-allowlisted accounts fail with
# NotAllowlistedError.CUSTOMER_NOT_ALLOWLISTED_FOR_THIS_FEATURE.

require 'optparse'
require 'google/ads/google_ads'

# [START generate_assets]
ASSET_GENERATION_CHANNEL_TYPES = %i[SEARCH PERFORMANCE_MAX DISPLAY DEMAND_GEN].freeze
ASSET_GENERATION_MAX_KEYWORDS = 15
ASSET_GENERATION_MAX_KEYWORD_LENGTH = 15

def generate_assets(
  customer_id,
  final_url = nil,
  freeform_prompt = 'Highlight seasonal travel deals with a warm, adventurous tone.',
  channel_type = :PERFORMANCE_MAX,
  ad_group_ad_resource_name = nil,
  keywords = []
)
  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.tr('-', '')
  normalized_channel = channel_type.to_s.strip.upcase.to_sym

  unless ASSET_GENERATION_CHANNEL_TYPES.include?(normalized_channel)
    raise ArgumentError, "Unsupported channel_type '#{channel_type}'. " \
      "Expected one of: #{ASSET_GENERATION_CHANNEL_TYPES.join(', ')}"
  end

  cleaned_url = normalize_optional_final_url(final_url)
  cleaned_prompt = freeform_prompt.to_s.strip

  asset_generation_service = client.service.asset_generation

  generate_text_assets(
    client,
    asset_generation_service,
    cleaned_customer_id,
    cleaned_url,
    cleaned_prompt,
    normalized_channel,
    ad_group_ad_resource_name,
    keywords,
  )

  if cleaned_url.empty? && cleaned_prompt.empty?
    puts 'Skipping image generation because neither final_url nor freeform_prompt was provided.'
  else
    generate_image_assets(
      client,
      asset_generation_service,
      cleaned_customer_id,
      cleaned_url,
      cleaned_prompt,
      normalized_channel,
    )
  end
end

def normalize_optional_final_url(final_url)
  cleaned = final_url.to_s.strip
  cleaned.start_with?('INSERT_') ? '' : cleaned
end

def normalize_keywords(keywords)
  cleaned = Array(keywords).map { |kw| kw.to_s.strip }.reject(&:empty?)
  if cleaned.size > ASSET_GENERATION_MAX_KEYWORDS
    raise ArgumentError,
      "At most #{ASSET_GENERATION_MAX_KEYWORDS} keywords are supported, got #{cleaned.size}."
  end

  too_long = cleaned.find { |kw| kw.length > ASSET_GENERATION_MAX_KEYWORD_LENGTH }
  if too_long
    raise ArgumentError,
      "Each keyword must be 1 to #{ASSET_GENERATION_MAX_KEYWORD_LENGTH} characters, " \
      "got '#{too_long}' (#{too_long.length} chars)."
  end

  cleaned
end

def generate_text_assets(
  client,
  service,
  customer_id,
  cleaned_url,
  cleaned_prompt,
  channel_type,
  ad_group_ad_resource_name,
  keywords = []
)
  cleaned_ad_group_ad = ad_group_ad_resource_name.to_s.strip
  cleaned_keywords = normalize_keywords(keywords)

  # Only append LONG_HEADLINE when advertising_channel_type is sent directly;
  # existing_ad_group_ad derives its campaign type on the backend (Search,
  # Display, or Demand Gen), and Search/Demand Gen reject LONG_HEADLINE.
  field_types = %i[HEADLINE DESCRIPTION]
  if cleaned_ad_group_ad.empty? && %i[PERFORMANCE_MAX DISPLAY].include?(channel_type)
    field_types << :LONG_HEADLINE
  end

  request_args = {
    customer_id: customer_id,
    asset_field_types: field_types,
  }
  request_args[:freeform_prompt] = cleaned_prompt unless cleaned_prompt.empty?
  request_args[:final_url] = cleaned_url unless cleaned_url.empty?
  request_args[:keywords] = cleaned_keywords unless cleaned_keywords.empty?

  # existing_generation_context and advertising_channel_type share the context
  # oneof; final_url and keywords are independent optional fields supported in
  # both modes (final_url is also used if the AdGroupAd lacks one).
  if cleaned_ad_group_ad.empty?
    if cleaned_url.empty?
      raise ArgumentError,
        'final_url is required for text generation unless ad_group_ad_resource_name is set.'
    end
    request_args[:advertising_channel_type] = channel_type
  else
    ad_group_ad_pattern = /\Acustomers\/#{Regexp.escape(customer_id)}\/adGroupAds\/\d+~\d+\z/
    unless ad_group_ad_pattern.match?(cleaned_ad_group_ad)
      raise ArgumentError,
        "ad_group_ad_resource_name must match 'customers/#{customer_id}/adGroupAds/" \
        "<ad_group_id>~<ad_id>', got '#{cleaned_ad_group_ad}'."
    end
    request_args[:existing_generation_context] =
      client.resource.asset_generation_existing_context do |ctx|
        ctx.existing_ad_group_ad = cleaned_ad_group_ad
      end
  end

  response = service.generate_text(**request_args)
  if response.generated_text.empty?
    puts 'No text assets were generated.'
    return
  end

  puts "Generated text assets (#{response.generated_text.size}):"
  response.generated_text.each do |item|
    puts "  - [#{item.asset_field_type}] '#{item.text}'"
  end
end

def generate_image_assets(
  client,
  service,
  customer_id,
  cleaned_url,
  cleaned_prompt,
  channel_type
)
  return if cleaned_url.empty? && cleaned_prompt.empty?

  image_field_types = %i[MARKETING_IMAGE SQUARE_MARKETING_IMAGE]
  if %i[PERFORMANCE_MAX DEMAND_GEN].include?(channel_type)
    image_field_types.push(:PORTRAIT_MARKETING_IMAGE, :TALL_PORTRAIT_MARKETING_IMAGE)
  end

  # freeform_generation and final_url_generation share the generation_type oneof
  # on GenerateImagesRequest, so demonstrate each populated input mode separately.
  unless cleaned_url.empty?
    url_response = service.generate_images(
      customer_id: customer_id,
      asset_field_types: image_field_types,
      advertising_channel_type: channel_type,
      final_url_generation: client.resource.final_url_image_generation_input do |input|
        input.final_url = cleaned_url
      end,
    )
    print_generated_images('final URL', url_response.generated_images)
  end

  unless cleaned_prompt.empty?
    prompt_response = service.generate_images(
      customer_id: customer_id,
      asset_field_types: image_field_types,
      advertising_channel_type: channel_type,
      freeform_generation: client.resource.freeform_image_generation_input do |input|
        input.freeform_prompt = cleaned_prompt
      end,
    )
    print_generated_images('freeform prompt', prompt_response.generated_images)
  end
end

def print_generated_images(source_label, generated_images)
  if generated_images.empty?
    puts "No image assets were generated from #{source_label}."
    return
  end

  # Note: image_temporary_url expires after a short window (typically within
  # 24 hours). Download the image bytes promptly and upload them via
  # AssetService to persist and link them to your campaigns.
  puts "Generated image assets from #{source_label} (#{generated_images.size}):"
  generated_images.each do |image|
    puts "  - [#{image.asset_field_type}] #{image.image_temporary_url}"
  end
end
# [END generate_assets]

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
  options[:final_url] = 'INSERT_FINAL_URL_HERE'
  options[:freeform_prompt] = 'Highlight seasonal travel deals with a warm, adventurous tone.'
  options[:channel_type] = :PERFORMANCE_MAX
  options[:ad_group_ad_resource_name] = nil
  options[:keywords] = []

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-u', '--final-url URL', String,
      'Indexed landing page URL (required unless --ad-group-ad-resource-name is set).') do |v|
      options[:final_url] = v
    end

    opts.on('-p', '--prompt PROMPT', String,
      'Freeform prompt to guide text and image generation.') do |v|
      options[:freeform_prompt] = v
    end

    opts.on('-k', '--keywords KEYWORD1,KEYWORD2', Array,
      'Optional comma-separated keywords (max 15, 1-15 chars each).') do |v|
      options[:keywords] = v
    end

    opts.on('-t', '--channel-type CHANNEL-TYPE', String,
      "Advertising channel type (#{ASSET_GENERATION_CHANNEL_TYPES.join(', ')}).") do |v|
      options[:channel_type] = v.strip.upcase.to_sym
    end

    opts.on('-a', '--ad-group-ad-resource-name RESOURCE-NAME', String,
      'Optional existing AdGroupAd resource name for text generation context.') do |v|
      options[:ad_group_ad_resource_name] = v
    end

    opts.separator ''
    opts.separator 'Help:'

    opts.on_tail('-h', '--help', 'Show this message') do
      puts opts
      exit
    end
  end
  opt_parser.parse!

  required_keys = [:customer_id]
  if options[:ad_group_ad_resource_name].to_s.strip.empty?
    required_keys << :final_url
  elsif options[:final_url].to_s.strip.start_with?('INSERT_')
    options[:final_url] = nil
  end

  missing = required_keys.select do |key|
    val = options[key].to_s.strip
    val.empty? || val.start_with?('INSERT_')
  end
  unless missing.empty?
    $stderr.puts "Missing required parameter(s): #{missing.join(', ')}"
    $stderr.puts opt_parser
    exit 1
  end

  begin
    generate_assets(
      options.fetch(:customer_id),
      options[:final_url],
      options[:freeform_prompt],
      options[:channel_type],
      options[:ad_group_ad_resource_name],
      options[:keywords],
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
