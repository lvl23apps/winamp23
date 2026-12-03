//
//  Item.swift
//  Winamp23
//
//  Created by Scotland on 03/12/2026.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
