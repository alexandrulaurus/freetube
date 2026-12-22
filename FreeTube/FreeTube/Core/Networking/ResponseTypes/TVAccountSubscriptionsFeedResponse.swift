//
//  TVAccountSubscriptionsFeedResponse.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 16/12/2026.
//

import Foundation
import OSLog
import YouTubeKit

/// A response to get the latest video from channels the YouTubeModel's account is subscribed to.
public struct TVAccountSubscriptionsFeedResponse: AuthenticatedContinuableResponse {
    private static let log = Logger(subsystem: "com.leshko.freetube", category: "TVAccountSubscriptionsFeedResponse")
    
    public static let headersType: HeaderTypes = .usersSubscriptionsFeedHeaders
    
    public static let parametersValidationList: ValidationList = [:]
    
    public var isDisconnected: Bool = true
    
    public var results: [YTVideo] = []
    
    public var continuationToken: String? = nil
    
    public var visitorData: String? = nil // will never be filled
    
    public static func decodeJSON(json: JSON) throws -> TVAccountSubscriptionsFeedResponse {
        var toReturn = TVAccountSubscriptionsFeedResponse()
    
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
        
        
        // MARK: validate FEsubscriptions
        guard let feed = json["responseContext"]["serviceTrackingParams"]
            .arrayValue
            .flatMap({ $0["params"].arrayValue })
            .first(where: { $0["key"].string == "browse_id" })?["value"].string,
              feed == "FEsubscriptions" else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Error while trying to get FEsubscriptions browse id."
            )
        }
        
        guard let tabs = json["contents", "tvBrowseRenderer", "content", "tvSecondaryNavRenderer", "sections"].arrayValue
            .first?["tvSecondaryNavSectionRenderer", "tabs"]
        else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Error while trying to get tabs."
            )
        }
        
        guard let tvSurfaceContentRenderer = tabs
            .arrayValue
            .first?["tabRenderer", "content", "tvSurfaceContentRenderer"] else {
            throw ResponseExtractionError(
                reponseType: Self.self,
                stepDescription: "Error while trying to get tvSurfaceContentRenderer."
            )
        }
        let continuations = tvSurfaceContentRenderer["content", "sectionListRenderer", "continuations"].arrayValue
        let continuation = continuations
            .compactMap { $0["nextContinuationData"]["continuation"].string }
            .first
        if let continuation {
            toReturn.continuationToken = continuation
        }
        
        let shelfs = tvSurfaceContentRenderer["content", "sectionListRenderer", "contents"]
            .arrayValue
            .map({$0["shelfRenderer"]})

        for (index, shelf) in shelfs.enumerated() {
            for tile in shelf["content", "horizontalListRenderer", "items"].arrayValue {
                guard var video = self.getVideoFromTileRenderer(tile) else { continue }
                if let name = video.channel?.name {
                    video.channel = self.getVideoChannel(tabs, for: name)
                }
                if let shortRenderType = shelf["tvhtml5ShelfRendererType"].string {
                    video.isShort = (shortRenderType == "TVHTML5_SHELF_RENDERER_TYPE_SHORTS")
                }
                if index == 0 {
                    video.isMostRelevant = true
                }
                toReturn.results.append(video)
            }
        }
        
        return toReturn
    }
    
    /// Struct representing the continuation ("load more videos" button)
    public struct Continuation: AuthenticatedResponse, ResponseContinuation {
        public static let headersType: HeaderTypes = .usersSubscriptionsFeedContinuationHeaders
        
        public static let parametersValidationList: ValidationList = [.continuation: .existenceValidator]
        
        public var isDisconnected: Bool = true
        
        /// Continuation token used to fetch more videos, nil if there is no more videos to fetch.
        public var continuationToken: String?
        
        /// Array of videos.
        public var results: [YTVideo] = []
        
        public static func decodeJSON(json: JSON) throws -> TVAccountSubscriptionsFeedResponse.Continuation {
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
                    guard var video = getVideoFromTileRenderer(tile) else { continue }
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
    
    /// "tileRenderer" parser, supports:
    /// - `TILE_CONTENT_TYPE_VIDEO`: fully
    /// - `TILE_CONTENT_TYPE_PLAYLIST`: fully
    /// - `TILE_CONTENT_TYPE_SHORTS`: partially, videos may or may not be parsed, untested
    /// - `TILE_CONTENT_TYPE_EDU`: unsupported
    public static func decodeJSON(json: JSON) -> YTVideo? {
        guard let videoId = json["contentId"].string else { return nil }
        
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
            } else if let text = item["lineItemRenderer"]["text"]["runs"][0]["text"].string {
                channel.name = text
            }
        }
        video.channel = channel
        
        // TODO:
        if let badges = json["badges"].array {
            video.memberOnly = badges.contains(where: { $0["metadataBadgeRenderer", "style"].string == "BADGE_STYLE_TYPE_MEMBERS_ONLY" })
        }
        
        if json["contentType"] == "TILE_CONTENT_TYPE_SHORTS" {
            video.isShort = true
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
                video.timeLength = timeStatus?["runs"].arrayValue.first?["text"].string
            }
            if let thumbnail = tileHeaderRenderer["thumbnail"],
               thumbnail.dictionary != nil {
                YTThumbnail.appendThumbnails(
                    json: thumbnail,
                    thumbnailList: &video.thumbnails
                )
            }
        }
        
        return video
    }
}
