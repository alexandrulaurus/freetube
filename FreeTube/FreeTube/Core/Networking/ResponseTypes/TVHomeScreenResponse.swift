//
//  TVHomeScreenResponse.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 17/12/2026.
//

import Foundation
import OSLog
import YouTubeKit

/// A response to get home page videos
public struct TVHomeScreenResponse: AuthenticatedContinuableResponse {
    private static let log = Logger(subsystem: "com.leshko.freetube", category: "TVAccountSubscriptionsFeedResponse")
    
    public static let headersType: HeaderTypes = .home
    
    public static let parametersValidationList: ValidationList = [:]
    
    public var isDisconnected: Bool = true
    
    public var results: [YTVideo] = []
    
    public var continuationToken: String? = nil
    
    public var visitorData: String? = nil // will never be filled
    
    public static func decodeJSON(json: JSON) throws -> TVHomeScreenResponse {
        var toReturn = TVHomeScreenResponse()
    
        guard let loggedIn = json["responseContext"]["serviceTrackingParams"]
            .arrayValue
            .flatMap({ $0["params"].arrayValue })
            .first(where: { $0["key"].string == "logged_in" })?["value"].string,
              loggedIn == "1" else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Logged out"
            )
        }
        
        toReturn.isDisconnected = false
        
        
        // MARK: validate FEtopics
        guard let feed = json["responseContext"]["serviceTrackingParams"]
            .arrayValue
            .flatMap({ $0["params"].arrayValue })
            .first(where: { $0["key"].string == "browse_id" })?["value"].string,
              feed == "FEtopics" else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Error while trying to get FEtopics browse id."
            )
        }
        
        guard let sectionListRenderer = json["contents",
                                             "tvBrowseRenderer",
                                             "content",
                                             "tvSurfaceContentRenderer",
                                             "content",
                                             "sectionListRenderer"].dictionary
        else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Error while trying to get sectionListRenderer."
            )
        }
        
        let continuation = sectionListRenderer["continuations"]?
            .arrayValue
            .compactMap { $0["nextContinuationData"]["continuation"].string }
            .first
        if let continuation {
            toReturn.continuationToken = continuation
        }

        sectionListRenderer["contents"]?
            .arrayValue
            .forEach { shelf in
                for tile in shelf["shelfRenderer", "content", "horizontalListRenderer", "items"].arrayValue {
                    guard var video = self.getVideoFromTileRenderer(tile) else { continue }
                    log.debug("Found video title=\(video.title) id=\(video.videoId) channelName=\(video.channel?.name ?? "")")
                    if let name = video.channel?.name {
                        // video.channel = self.getVideoChannel(tabs, for: name)
                    }
                    // TODO: check isMix
                    toReturn.results.append(video)
                }
            }
        
        return toReturn
    }
    
    /// Struct representing the continuation ("load more videos" button)
    public struct Continuation: AuthenticatedResponse, ResponseContinuation {
        public static let headersType: HeaderTypes = .homeVideosContinuationHeader
        
        public static let parametersValidationList: ValidationList = [.continuation: .existenceValidator]
        
        public var isDisconnected: Bool = true
        
        /// Continuation token used to fetch more videos, nil if there is no more videos to fetch.
        public var continuationToken: String?
        
        /// Array of videos.
        public var results: [YTVideo] = []
        
        public static func decodeJSON(json: JSON) throws -> TVHomeScreenResponse.Continuation {
            var toReturn = Continuation()
            
            guard let loggedIn = json["responseContext"]["serviceTrackingParams"]
                .arrayValue
                .flatMap({ $0["params"].arrayValue })
                .first(where: { $0["key"].string == "logged_in" })?["value"].string,
                  loggedIn == "1" else {
                throw ResponseExtractionError(
                    reponseType: Self.self,
                    stepDescription: "Logged out"
                )
            }
            
            toReturn.isDisconnected = false
            
            // MARK: validate FEtopics
            guard let feed = json["responseContext"]["serviceTrackingParams"]
                .arrayValue
                .flatMap({ $0["params"].arrayValue })
                .first(where: { $0["key"].string == "browse_id" })?["value"].string,
                  feed == "FEtopics" else {
                throw ResponseExtractionError(
                    reponseType: Self.self,
                    stepDescription: "Error while trying to get FEtopics browse id."
                )
            }
            
            let continuations = json["continuationContents", "sectionListContinuation", "continuations"].arrayValue
            let continuation = continuations
                .compactMap { $0["nextContinuationData"]["continuation"].string }
                .first
            if let continuation {
                toReturn.continuationToken = continuation
            }
            
            let shelfs = json["continuationContents", "sectionListContinuation", "contents"]
                .arrayValue
                .map({$0["shelfRenderer"]})

            for shelf in shelfs {
                for tile in shelf["content", "horizontalListRenderer", "items"].arrayValue {
                    guard let video = getVideoFromTileRenderer(tile) else { continue }
                    toReturn.results.append(video)
                }
            }
            
            return toReturn
        }
    }
    
    private static func getVideoFromTileRenderer(_ json: JSON) -> YTVideo? {
        if json["tileRenderer"].exists() {
            return decodeJSON(json: json["tileRenderer"])
        }
        return nil
    }
    
    public static func getVideoChannel(_ json: JSON, for name: String) -> YTLittleChannelInfos {
        var channel = YTLittleChannelInfos(channelId: "", name: name)
        if let tabRenderer = json
            .arrayValue
            .first(where: {
                return $0["tabRenderer", "accessibility", "accessibilityData", "label"].string == name
            })?["tabRenderer"] {
            YTThumbnail.appendThumbnails(json: tabRenderer["thumbnail"], thumbnailList: &channel.thumbnails)
        }
        return channel
    }
    
    public static func decodeJSON(json: JSON) -> YTVideo? {
        guard let videoId = json["contentId"].string, json["contentType"] != "TILE_CONTENT_TYPE_CHANNEL" else { return nil }
        
        var video = YTVideo(videoId: videoId)
                    
        if let title = json["metadata", "tileMetadataRenderer", "title", "simpleText"].string {
            video.title = title
        }
        
        /// No `channelId` provided in this response but it's not needed, add blank to not refactor `YTLittleChannelInfos`
        var channel = YTLittleChannelInfos(channelId: "")
        let items = json["metadata", "tileMetadataRenderer", "lines"][0]["lineRenderer"]["items"]
        for (idx, item) in items.arrayValue.enumerated() {
            if let text = item["lineItemRenderer"]["text"]["simpleText"].string {
                switch idx {
                case 0:
                    channel.name = text
                    break
                case 3:
                    video.viewCount = text
                    break
                case 5:
                    video.timePosted = text
                    break
                default: break
                }
            }
        }
        video.channel = channel
        
        // TODO: revisit this
        if let badges = json["badges"].array {
            video.memberOnly = badges.contains(where: { $0["metadataBadgeRenderer", "style"].string == "BADGE_STYLE_TYPE_MEMBERS_ONLY" })
        }
        
        if let tileHeaderRenderer = json["header", "tileHeaderRenderer"].dictionary {
            let timeStatus = tileHeaderRenderer["thumbnailOverlays"]?
                .arrayValue
                .compactMap { $0["thumbnailOverlayTimeStatusRenderer"]["text"] }
                .first {
                    $0["simpleText"].string != nil ||
                    $0["runs"].arrayValue.first?["text"].string != nil
                }

            if let timeLength = timeStatus?["simpleText"].string {
                video.timeLength = timeLength
            } else if timeStatus?["runs"].arrayValue.first?["text"].string != nil {
                video.timeLength = "Mix"
            }

            if let thumbnail = tileHeaderRenderer["thumbnail"], thumbnail.dictionary != nil {
                YTThumbnail.appendThumbnails(
                    json: thumbnail,
                    thumbnailList: &video.thumbnails
                )
            }
        }
        
        return video
    }
    
}
