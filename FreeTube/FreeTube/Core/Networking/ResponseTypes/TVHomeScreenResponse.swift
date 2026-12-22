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
    private static let log = Logger(subsystem: "com.leshko.freetube", category: "TVHomeScreenResponse")
    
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
                    guard let video = self.getVideoFromTileRenderer(tile) else { continue }
                    log.debug("Found video title=\(video.title) id=\(video.videoId) channelName=\(video.channel?.name ?? "")")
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
    
    /// "tileRenderer" parser, supports:
    /// - `TILE_CONTENT_TYPE_VIDEO`: fully
    /// - `TILE_CONTENT_TYPE_PLAYLIST`: fully
    /// - `TILE_CONTENT_TYPE_SHORTS`: partially, videos may or may not be parsed, untested
    /// - `TILE_CONTENT_TYPE_EDU`: unsupported
    public static func decodeJSON(json: JSON) -> YTVideo? {
        log.debug("parsing contentType=\(json["contentType"])")
        guard json["contentType"] != "TILE_CONTENT_TYPE_CHANNEL" else {
            return nil
        }
        guard let videoId = json["onSelectCommand", "watchEndpoint", "videoId"].string else { return nil }
        
        var video = YTVideo(videoId: videoId)
        if let playlistId = json["onSelectCommand", "watchEndpoint", "playlistId"].string {
            video.playlistId = playlistId
        }
                    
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
