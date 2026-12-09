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
# This example demonstrates cross-product account linking and YouTube video
# data linking using ProductLinkInvitationService and DataLinkService (plus
# GoogleAdsService to list existing links).
#
# Specifically, it demonstrates:
# 1) Listing existing ProductLink and DataLink resources in the account.
# 2) Creating an Advertising Partner product link invitation with the required
#    allowed_domain property, and accepting or rejecting invitations.
# 3) Creating, updating, and removing YouTube video DataLink resources (with
#    optional brand channel metadata).

require 'optparse'
require 'google/ads/google_ads'

# [START manage_product_and_data_links]
PRODUCT_LINK_INVITATION_STATUSES = %i[ACCEPTED REJECTED].freeze
DATA_LINK_UPDATE_STATUSES = %i[ENABLED REJECTED REVOKED].freeze

# Lists existing product and video data links and runs any requested product
# link or YouTube video DataLink operations for the customer account.
#
# Args:
#   customer_id: The Google Ads customer ID (with or without hyphens).
#   partner_customer_id: Optional Advertising Partner customer ID to invite
#     (must be paired with allowed_domain).
#   allowed_domain: Optional domain (e.g., 'example.com') permitted for the
#     Advertising Partner link (must be paired with partner_customer_id).
#   youtube_channel_id: Optional YouTube channel ID owning the target video
#     (must be paired with youtube_video_id).
#   youtube_video_id: Optional 11-character YouTube video ID to link (must be
#     paired with youtube_channel_id).
#   brand_channel_id: Optional YouTube brand channel ID providing creator link
#     metadata when creating a YouTube video DataLink.
#   invitation_resource_name: Optional ProductLinkInvitation resource name to
#     update (must be paired with invitation_status).
#   invitation_status: Optional target status for invitation_resource_name
#     (ACCEPTED or REJECTED; to revoke a sent invitation, call
#     ProductLinkInvitationService.remove_product_link_invitation).
#   data_link_resource_name: Optional DataLink resource name whose status
#     should be updated (must be paired with data_link_status).
#   data_link_status: Optional target status for data_link_resource_name
#     (ENABLED, REJECTED, or REVOKED; to disable an active link, use
#     remove_data_link_resource_name).
#   remove_data_link_resource_name: Optional DataLink resource name to remove.
#
# Raises:
#   ArgumentError: If paired arguments are only partially supplied or if a
#     requested status value is unsupported.
def manage_product_and_data_links(
  customer_id,
  partner_customer_id = nil,
  allowed_domain = nil,
  youtube_channel_id = nil,
  youtube_video_id = nil,
  brand_channel_id = nil,
  invitation_resource_name = nil,
  invitation_status = nil,
  data_link_resource_name = nil,
  data_link_status = nil,
  remove_data_link_resource_name = nil
)
  validate_paired_link_arguments(
    partner_customer_id: partner_customer_id,
    allowed_domain: allowed_domain,
    youtube_channel_id: youtube_channel_id,
    youtube_video_id: youtube_video_id,
    invitation_resource_name: invitation_resource_name,
    invitation_status: invitation_status,
    data_link_resource_name: data_link_resource_name,
    data_link_status: data_link_status,
  )

  # GoogleAdsClient will read a config file from
  # ENV['HOME']/google_ads_config.rb when called without parameters.
  client = Google::Ads::GoogleAds::GoogleAdsClient.new
  cleaned_customer_id = customer_id.to_s.strip.tr('-', '')

  list_existing_links(client, cleaned_customer_id)

  if !partner_customer_id.to_s.strip.empty? && !allowed_domain.to_s.strip.empty?
    cleaned_partner_id = partner_customer_id.to_s.strip.tr('-', '')
    cleaned_domain = allowed_domain.to_s.strip
    create_advertising_partner_invitation(
      client,
      cleaned_customer_id,
      cleaned_partner_id,
      cleaned_domain,
    )
  end

  unless invitation_resource_name.to_s.strip.empty?
    update_product_link_invitation_status(
      client,
      cleaned_customer_id,
      invitation_resource_name.to_s.strip,
      invitation_status,
    )
  end

  if !youtube_channel_id.to_s.strip.empty? && !youtube_video_id.to_s.strip.empty?
    create_youtube_video_data_link(
      client,
      cleaned_customer_id,
      youtube_channel_id.to_s.strip,
      youtube_video_id.to_s.strip,
      brand_channel_id,
    )
  end

  unless data_link_resource_name.to_s.strip.empty?
    update_youtube_video_data_link_status(
      client,
      cleaned_customer_id,
      data_link_resource_name.to_s.strip,
      data_link_status,
    )
  end

  unless remove_data_link_resource_name.to_s.strip.empty?
    remove_youtube_video_data_link(
      client,
      cleaned_customer_id,
      remove_data_link_resource_name.to_s.strip,
    )
  end
end

# Validates that mutually dependent argument pairs are either both populated
# or both omitted before issuing any API requests.
#
# Args:
#   partner_customer_id: Advertising Partner customer ID (paired with allowed_domain).
#   allowed_domain: Allowed domain for Advertising Partner links.
#   youtube_channel_id: YouTube channel ID (paired with youtube_video_id).
#   youtube_video_id: YouTube video ID (paired with youtube_channel_id).
#   invitation_resource_name: ProductLinkInvitation resource name (paired with invitation_status).
#   invitation_status: Target ProductLinkInvitationStatus.
#   data_link_resource_name: DataLink resource name (paired with data_link_status).
#   data_link_status: Target DataLinkStatus.
#
# Raises:
#   ArgumentError: If only one value in any required pair is provided.
def validate_paired_link_arguments(
  partner_customer_id:,
  allowed_domain:,
  youtube_channel_id:,
  youtube_video_id:,
  invitation_resource_name:,
  invitation_status:,
  data_link_resource_name:,
  data_link_status:
)
  if partner_customer_id.to_s.strip.empty? ^ allowed_domain.to_s.strip.empty?
    raise ArgumentError,
      'partner_customer_id and allowed_domain must both be provided together.'
  end

  if youtube_channel_id.to_s.strip.empty? ^ youtube_video_id.to_s.strip.empty?
    raise ArgumentError,
      'youtube_channel_id and youtube_video_id must both be provided together.'
  end

  if invitation_resource_name.to_s.strip.empty? ^ invitation_status.to_s.strip.empty?
    raise ArgumentError,
      'invitation_resource_name and invitation_status must both be provided together.'
  end

  if data_link_resource_name.to_s.strip.empty? ^ data_link_status.to_s.strip.empty?
    raise ArgumentError,
      'data_link_resource_name and data_link_status must both be provided together.'
  end
end

# Queries and prints all existing ProductLink resources and YouTube VIDEO
# DataLink resources in the customer account.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
def list_existing_links(client, customer_id)
  product_link_query = <<~QUERY
    SELECT
      product_link.resource_name,
      product_link.product_link_id,
      product_link.type
    FROM product_link
  QUERY

  product_links = client.service.google_ads.search(
    customer_id: customer_id,
    query: product_link_query,
  )
  puts 'Existing product links:'
  product_links.each do |row|
    link = row.product_link
    puts "  - #{link.resource_name} (ID: #{link.product_link_id}, type: #{link.type})"
  end

  data_link_query = <<~QUERY
    SELECT
      data_link.resource_name,
      data_link.status,
      data_link.youtube_video.channel_id,
      data_link.youtube_video.video_id
    FROM data_link
    WHERE data_link.type = 'VIDEO'
  QUERY

  data_links = client.service.google_ads.search(
    customer_id: customer_id,
    query: data_link_query,
  )
  puts 'Existing YouTube video data links:'
  data_links.each do |row|
    dl = row.data_link
    puts "  - #{dl.resource_name} (status: #{dl.status}, " \
      "channel: #{dl.youtube_video&.channel_id}, video: #{dl.youtube_video&.video_id})"
  end
end

# Sends a ProductLinkInvitation to an Advertising Partner account using
# ProductLinkInvitationService. The partner account must subsequently accept
# the invitation before the link becomes active.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
#   partner_customer_id: The Advertising Partner customer ID without hyphens.
#   allowed_domain: The domain (e.g., 'example.com') authorized for the partner link.
def create_advertising_partner_invitation(
  client,
  customer_id,
  partner_customer_id,
  allowed_domain
)
  # Do not set status on creation; the server initializes it to REQUESTED.
  # Starting in v25, advertising_partner_properties.allowed_domain is required.
  invitation = client.resource.product_link_invitation do |inv|
    inv.advertising_partner =
      client.resource.advertising_partner_link_invitation_identifier do |ap|
        ap.customer = client.path.customer(partner_customer_id)
      end
    inv.advertising_partner_properties =
      client.resource.advertising_partner_link_invitation_properties do |props|
        props.allowed_domain = allowed_domain
      end
  end

  response = client.service.product_link_invitation.create_product_link_invitation(
    customer_id: customer_id,
    product_link_invitation: invitation,
  )
  puts "Created Advertising Partner link invitation: '#{response.resource_name}'"
end

# Updates the status of an existing ProductLinkInvitation to accept or reject a
# pending invitation. To revoke a sent invitation, call
# ProductLinkInvitationService.remove_product_link_invitation instead.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
#   invitation_resource_name: Resource name of the ProductLinkInvitation to update
#     (format: 'customers/{customer_id}/productLinkInvitations/{invitation_id}').
#   status: Target status string or symbol (ACCEPTED or REJECTED).
#
# Raises:
#   ArgumentError: If status is not one of PRODUCT_LINK_INVITATION_STATUSES.
def update_product_link_invitation_status(
  client,
  customer_id,
  invitation_resource_name,
  status
)
  normalized_status = status.to_s.strip.upcase.to_sym
  unless PRODUCT_LINK_INVITATION_STATUSES.include?(normalized_status)
    raise ArgumentError, "Unsupported invitation_status '#{status}'. " \
      "Expected one of: #{PRODUCT_LINK_INVITATION_STATUSES.join(', ')}"
  end

  response = client.service.product_link_invitation.update_product_link_invitation(
    customer_id: customer_id,
    resource_name: invitation_resource_name,
    product_link_invitation_status: normalized_status,
  )
  puts "Updated product link invitation '#{response.resource_name}' to #{normalized_status}."
end

# Creates a YouTube video DataLink request via DataLinkService so the linked
# video can be used in Google Ads campaigns once approved by the channel owner.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
#   youtube_channel_id: The YouTube channel ID that owns the video.
#   youtube_video_id: The 11-character YouTube video ID to link.
#   brand_channel_id: Optional YouTube brand channel ID attached as
#     youtube_link_metadata for creator partnership context.
def create_youtube_video_data_link(
  client,
  customer_id,
  youtube_channel_id,
  youtube_video_id,
  brand_channel_id = nil
)
  # Do not set status on creation; the server initializes it to REQUESTED.
  data_link = client.resource.data_link do |dl|
    dl.youtube_video = client.resource.youtube_video_identifier do |yt|
      yt.channel_id = youtube_channel_id
      yt.video_id = youtube_video_id
    end
    cleaned_brand_channel = brand_channel_id.to_s.strip
    unless cleaned_brand_channel.empty?
      dl.youtube_link_metadata = client.resource.youtube_link_metadata do |meta|
        meta.brand_channel_id = cleaned_brand_channel
      end
    end
  end

  response = client.service.data_link.create_data_link(
    customer_id: customer_id,
    data_link: data_link,
  )
  puts "Created YouTube video data link request: '#{response.resource_name}'"
end

# Updates the status of an existing YouTube video DataLink via DataLinkService
# (for example, enabling an approved link, rejecting a request, or revoking a
# pending request). To disable an active DataLink, call
# DataLinkService.remove_data_link instead.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
#   data_link_resource_name: Resource name of the DataLink to update
#     (format: 'customers/{customer_id}/dataLinks/{product_link_id}~{data_link_id}').
#   status: Target status string or symbol (ENABLED, REJECTED, or REVOKED).
#
# Raises:
#   ArgumentError: If status is not one of DATA_LINK_UPDATE_STATUSES.
def update_youtube_video_data_link_status(
  client,
  customer_id,
  data_link_resource_name,
  status
)
  normalized_status = status.to_s.strip.upcase.to_sym
  unless DATA_LINK_UPDATE_STATUSES.include?(normalized_status)
    raise ArgumentError, "Unsupported data_link_status '#{status}'. " \
      "Expected one of: #{DATA_LINK_UPDATE_STATUSES.join(', ')}"
  end

  response = client.service.data_link.update_data_link(
    customer_id: customer_id,
    resource_name: data_link_resource_name,
    data_link_status: normalized_status,
  )
  puts "Updated YouTube video data link '#{response.resource_name}' to #{normalized_status}."
end

# Removes an existing YouTube video DataLink via DataLinkService.
#
# Args:
#   client: An initialized GoogleAdsClient instance.
#   customer_id: The Google Ads customer ID without hyphens.
#   data_link_resource_name: Resource name of the DataLink to remove
#     (format: 'customers/{customer_id}/dataLinks/{product_link_id}~{data_link_id}').
def remove_youtube_video_data_link(client, customer_id, data_link_resource_name)
  response = client.service.data_link.remove_data_link(
    customer_id: customer_id,
    resource_name: data_link_resource_name,
  )
  puts "Removed YouTube video data link: '#{response.resource_name}'"
end
# [END manage_product_and_data_links]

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
  options[:partner_customer_id] = nil
  options[:allowed_domain] = nil
  options[:youtube_channel_id] = nil
  options[:youtube_video_id] = nil
  options[:brand_channel_id] = nil
  options[:invitation_resource_name] = nil
  options[:invitation_status] = nil
  options[:data_link_resource_name] = nil
  options[:data_link_status] = nil
  options[:remove_data_link_resource_name] = nil

  opt_parser = OptionParser.new do |opts|
    opts.banner = "Usage: #{File.basename(__FILE__)} [options]"

    opts.separator ''
    opts.separator 'Options:'

    opts.on('-C', '--customer-id CUSTOMER-ID', String, 'The Google Ads customer ID.') do |v|
      options[:customer_id] = v
    end

    opts.on('-p', '--partner-customer-id PARTNER-ID', String,
      'Optional Advertising Partner customer ID to invite.') do |v|
      options[:partner_customer_id] = v
    end

    opts.on('-d', '--allowed-domain DOMAIN', String,
      'Allowed domain (e.g., example.com) required for Advertising Partner invitations.') do |v|
      options[:allowed_domain] = v
    end

    opts.on('--invitation-resource-name RESOURCE-NAME', String,
      'Optional ProductLinkInvitation resource name to update.') do |v|
      options[:invitation_resource_name] = v
    end

    opts.on('--invitation-status STATUS', String,
      "Target invitation status (#{PRODUCT_LINK_INVITATION_STATUSES.join(', ')}).") do |v|
      options[:invitation_status] = v
    end

    opts.on('-y', '--youtube-channel-id CHANNEL-ID', String,
      'Optional YouTube channel ID owning the video to link.') do |v|
      options[:youtube_channel_id] = v
    end

    opts.on('-v', '--youtube-video-id VIDEO-ID', String,
      'Optional 11-character YouTube video ID to link.') do |v|
      options[:youtube_video_id] = v
    end

    opts.on('-b', '--brand-channel-id BRAND-CHANNEL-ID', String,
      'Optional YouTube brand channel ID for creator link context.') do |v|
      options[:brand_channel_id] = v
    end

    opts.on('--data-link-resource-name RESOURCE-NAME', String,
      'Optional DataLink resource name whose status should be updated.') do |v|
      options[:data_link_resource_name] = v
    end

    opts.on('--data-link-status STATUS', String,
      "Target DataLink status (#{DATA_LINK_UPDATE_STATUSES.join(', ')}).") do |v|
      options[:data_link_status] = v
    end

    opts.on('--remove-data-link-resource-name RESOURCE-NAME', String,
      'Optional DataLink resource name to remove.') do |v|
      options[:remove_data_link_resource_name] = v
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
    manage_product_and_data_links(
      options.fetch(:customer_id),
      options[:partner_customer_id],
      options[:allowed_domain],
      options[:youtube_channel_id],
      options[:youtube_video_id],
      options[:brand_channel_id],
      options[:invitation_resource_name],
      options[:invitation_status],
      options[:data_link_resource_name],
      options[:data_link_status],
      options[:remove_data_link_resource_name],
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
