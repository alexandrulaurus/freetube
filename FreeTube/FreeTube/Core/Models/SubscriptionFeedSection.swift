//
//  SubscriptionFeedSection.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 15/12/2026.
//
import Foundation

struct SubscriptionFeedSection: Identifiable, Sendable {
    let id: String
    let title: String?
    let videos: [Video]
}

struct SubscriptionFeed: Sendable {
    let sections: [SubscriptionFeedSection]
    let continuationToken: String?
}
