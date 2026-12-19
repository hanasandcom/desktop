import Foundation

enum DesktopRouteSearchMatcher {
    static func exactMatches<Item>(
        query: String,
        items: [Item],
        title: (Item) -> String,
        path: (Item) -> String?,
        aliases: (Item) -> [String],
        identifier: (Item) -> String,
        prefer: (Item, Item) -> Bool
    ) -> [Item] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return [] }
        let exactPaths = items.filter { path($0).map { normalized($0) == needle } ?? false }
        let titleMatches = exactPaths.isEmpty ? items.filter { normalized(title($0)) == needle } : exactPaths
        let matches = titleMatches.isEmpty
            ? items.filter { item in aliases(item).contains(where: { normalized($0) == needle }) }
            : titleMatches
        var seen = Set<String>()
        return matches.sorted(by: prefer).filter { item in
            seen.insert(path(item) ?? identifier(item)).inserted
        }
    }

    static func orderedResults<Item>(
        query: String,
        items: [Item],
        title: (Item) -> String,
        path: (Item) -> String?,
        aliases: (Item) -> [String],
        searchableText: (Item) -> String,
        identifier: (Item) -> String,
        prefer: (Item, Item) -> Bool,
        score: (Item) -> Int
    ) -> [Item] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return items }

        let exact = exactMatches(
            query: query,
            items: items,
            title: title,
            path: path,
            aliases: aliases,
            identifier: identifier,
            prefer: prefer
        )
        let exactKeys = Set(exact.map { path($0) ?? identifier($0) })
        let remaining = items.filter { item in
            let key = path(item) ?? identifier(item)
            guard !exactKeys.contains(key) else { return false }
            return normalized(searchableText(item)).contains(needle)
                || aliases(item).contains(where: { normalized($0).contains(needle) })
        }.sorted { score($0) > score($1) }

        return exact + remaining
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func aliases(title: String, path: String) -> [String] {
        var values = [path, path.replacingOccurrences(of: "/", with: " "), title]
        let localizedTitles: [String: [String]] = [
            "chat": ["Samtale", "Conversación"],
            "control": ["Kontroll", "Control"],
            "dashboard": ["Oversikt", "Panel"],
            "workspace": ["Arbeidsområde", "Espacio de trabajo"],
            "mail": ["E-post", "Correo"],
            "documents": ["Dokumenter", "Documentos"],
            "images": ["Bilder", "Imágenes"],
            "infrastructure": ["Infrastruktur", "Infraestructura"],
            "updates": ["Oppdateringer", "Actualizaciones"],
            "settings": ["Innstillinger", "Configuración"],
            "hosts": ["Verter", "Servidores"],
            "vms": ["Virtuelle maskiner", "Máquinas virtuales"],
            "repositories": ["Kodelagre", "Repositorios"],
            "notes": ["Notater", "Notas"],
            "profile": ["Profil", "Perfil"],
            "logs": ["Logger", "Registros"],
            "users": ["Brukere", "Usuarios"],
            "organizations": ["Organisasjoner", "Organizaciones"],
            "subscription": ["Abonnement", "Suscripción"],
            "status": ["Tjenestestatus", "Estado del servicio"],
            "tools": ["Verktøy", "Herramientas"],
            "cases": ["Saker", "Casos"],
            "rules": ["Regler", "Reglas"],
        ]
        if let translations = localizedTitles[title.lowercased()] { values += translations }
        let normalizedPath = path.lowercased()
        if normalizedPath == "/vms" || normalizedPath.contains("virtual-machine") {
            values += ["vm", "vms", "virtual machines", "virtuelle maskiner", "máquinas virtuales"]
        }
        if normalizedPath.contains("host") || normalizedPath.contains("infrastructure") || normalizedPath == "/system" {
            values += ["servers", "hosts", "infrastructure", "servere", "verter", "infraestructura"]
        }
        if normalizedPath.contains("mail") { values += ["email", "e-mail", "correo"] }
        if normalizedPath.contains("image") { values += ["gallery", "photos", "bilder", "imágenes"] }
        if normalizedPath.contains("document") || normalizedPath.contains("scan") {
            values += ["docs", "documents", "documentos"]
        }
        if normalizedPath.contains("setting") { values += ["preferences", "innstillinger", "configuración"] }
        return Array(Set(values)).sorted()
    }
}
