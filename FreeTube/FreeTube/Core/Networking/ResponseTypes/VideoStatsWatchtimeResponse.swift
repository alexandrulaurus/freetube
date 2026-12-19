//
//  VideoStatsPlaybackWatchtimeResponse.swift
//  YouTubeKit
//
//  Created by Alexandru Laurus on 20/12/2026.
//

import Foundation
import YouTubeKit

public struct VideoStatsWatchtimeResponse: YouTubeResponse {
    public static let headersType: HeaderTypes = .customHeaders("watchtime")
    
    public static let parametersValidationList: ValidationList = [:]
    
    // Overwrite the data processing
    public static func decodeData(data: Data) throws -> VideoStatsWatchtimeResponse {

        let body = String(decoding: data, as: UTF8.self)
        
        // TODO: throw in case logged out
        return VideoStatsWatchtimeResponse()
    }
    
    public static func decodeJSON(json: JSON) throws -> VideoStatsWatchtimeResponse {
        let toReturn = VideoStatsWatchtimeResponse()
        return toReturn
    }
}
