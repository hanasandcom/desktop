/// Keep the end of the list the user is reading when the retained window fills.
enum LogEventWindow {
  static func older<Event: Identifiable>(_ page: [Event], after events: [Event], limit: Int) -> [Event] {
    var seen = Set(events.map(\.id))
    let additions = page.filter { seen.insert($0.id).inserted }
    return Array((events + additions).suffix(limit))
  }

  static func latest<Event: Identifiable>(_ page: [Event], before events: [Event], limit: Int) -> [Event] {
    var seen = Set<Event.ID>()
    return Array((page + events).filter { seen.insert($0.id).inserted }.prefix(limit))
  }
}
