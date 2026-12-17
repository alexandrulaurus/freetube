//
//  TVChannelSubscriptionResponse.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 16/12/2026.
//

import OSLog
import YouTubeKit

/// A response to get all the channels the YouTubeModel's account is subscribed to.
public struct TVChannelSubscriptionResponse: YouTubeResponse {
    private static let log = AppLog(subsystem: "com.leshko.freetube", category: "TVChannelSubscriptionResponse")
    
    public static let headersType: HeaderTypes = .customHeaders("channelSubscriptions")
    
    public static let parametersValidationList: ValidationList = [:]
    
    public var isDisconnected: Bool = true
    
    public var results: [String : YTLittleChannelInfos] = [:]
    
    public var continuationToken: String? = nil
    
    public var visitorData: String? = nil // will never be filled
    
    public static func decodeJSON(json: JSON) throws -> TVChannelSubscriptionResponse {
        var toReturn = TVChannelSubscriptionResponse()
        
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

        for channelTab in tabs.arrayValue.dropFirst(1) {
            let channel = self.getVideoChannel(channelTab)
            if let name = channel.name {
                toReturn.results[name] = channel
            }
            
        }
        
        return toReturn
    }
    
    public static func getVideoChannel(_ json: JSON) -> YTLittleChannelInfos {
        var channel = YTLittleChannelInfos(channelId: "")
        channel.name = json["tabRenderer", "accessibility", "accessibilityData", "label"].string
        YTThumbnail.appendThumbnails(json: json["tabRenderer", "thumbnail"], thumbnailList: &channel.thumbnails)
        return channel
    }
}
