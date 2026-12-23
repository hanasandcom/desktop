import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

enum DesktopLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case norwegian = "nb"
    case spanish = "es"

    var id: String { rawValue }
    var locale: Locale { Locale(identifier: rawValue) }

    var name: String {
        switch self {
        case .english: "English"
        case .norwegian: "Norsk"
        case .spanish: "Español"
        }
    }

    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .norwegian: "🇳🇴"
        case .spanish: "🇪🇸"
        }
    }

    static var settingsOrder: [DesktopLanguage] { [.english, .spanish, .norwegian] }

    static func saved(_ code: String) -> DesktopLanguage {
        DesktopLanguage(rawValue: code) ?? .english
    }
}

enum DesktopCopy {
    static func text(_ key: String, language: DesktopLanguage) -> String {
        let translations: [String: [DesktopLanguage: String]] = [
            "language": [.english: "Language", .norwegian: "Språk", .spanish: "Idioma"],
            "updates": [.english: "Updates", .norwegian: "Oppdateringer", .spanish: "Actualizaciones"],
            "versionHistory": [.english: "Version history", .norwegian: "Versjonshistorikk", .spanish: "Historial de versiones"],
            "releaseNotes": [.english: "Release notes", .norwegian: "Versjonsnotater", .spanish: "Notas de la versión"],
            "browserWorking": [.english: "Checking browser", .norwegian: "Sjekker nettleseren", .spanish: "Revisando el navegador"],
            "usingBrowser": [.english: "Using Chrome", .norwegian: "Bruker Chrome", .spanish: "Usando Chrome"],
            "openBrowserPreview": [.english: "Open interactive browser preview", .norwegian: "Åpne interaktiv nettleserforhåndsvisning", .spanish: "Abrir vista previa interactiva del navegador"],
            "emptyHistory": [.english: "Release notes will appear here as versions are published.", .norwegian: "Versjonsnotater vises her når nye versjoner publiseres.", .spanish: "Las notas aparecerán aquí cuando se publiquen nuevas versiones."],
            "installed": [.english: "Installed", .norwegian: "Installert", .spanish: "Instalada"],
            "latest": [.english: "Latest", .norwegian: "Nyeste", .spanish: "Más reciente"],
            "updatePackage": [.english: "Update package", .norwegian: "Oppdateringspakke", .spanish: "Paquete de actualización"],
            "installedUpdate": [.english: "Installed update", .norwegian: "Installert oppdatering", .spanish: "Actualización instalada"],
            "backgroundInstall": [.english: "New versions are automatically installed in the background.", .norwegian: "Nye versjoner installeres automatisk i bakgrunnen.", .spanish: "Las nuevas versiones se instalan automáticamente en segundo plano."],
            "readyInSupport": [.english: "Ready in Application Support", .norwegian: "Klar i Application Support", .spanish: "Lista en Application Support"],
            "upToDate": [.english: "Up to date", .norwegian: "Oppdatert", .spanish: "Actualizada"],
            "checking": [.english: "Checking", .norwegian: "Ser etter oppdateringer", .spanish: "Buscando actualizaciones"],
            "downloading": [.english: "Downloading", .norwegian: "Laster ned", .spanish: "Descargando"],
            "installing": [.english: "Installing", .norwegian: "Installerer", .spanish: "Instalando"],
            "updateStaged": [.english: "Update staged", .norwegian: "Oppdatering klargjort", .spanish: "Actualización preparada"],
            "noPackage": [.english: "No package", .norwegian: "Ingen pakke", .spanish: "Sin paquete"],
            "ready": [.english: "Ready", .norwegian: "Klar", .spanish: "Lista"],
            "idle": [.english: "Idle", .norwegian: "Inaktiv", .spanish: "Inactiva"],
            "today": [.english: "Today", .norwegian: "I dag", .spanish: "Hoy"],
            "yesterday": [.english: "Yesterday", .norwegian: "I går", .spanish: "Ayer"],
            "version": [.english: "Version", .norwegian: "Versjon", .spanish: "Versión"],
            "restartInstalled": [.english: "Version %@ is installed and will be used next time you restart the app.", .norwegian: "Versjon %@ er installert og brukes neste gang du starter appen på nytt.", .spanish: "La versión %@ está instalada y se usará la próxima vez que reinicies la aplicación."],
            "relaunching": [.english: "Version %@ is installed. Relaunching Hanasand…", .norwegian: "Versjon %@ er installert. Starter Hanasand på nytt…", .spanish: "La versión %@ está instalada. Reiniciando Hanasand…"],
            "versionOnly": [.english: "Version %@.", .norwegian: "Versjon %@.", .spanish: "Versión %@."],
            "unavailableVersion": [.english: "Version %@ is listed, but its desktop package is not available yet.", .norwegian: "Versjon %@ er oppført, men skrivebordspakken er ikke tilgjengelig ennå.", .spanish: "La versión %@ está publicada, pero su paquete de escritorio aún no está disponible."],
        ]
        return translations[key]?[language] ?? translations[key]?[.english] ?? key
    }

    static func releaseNotes(version: String, original: String, language: DesktopLanguage) -> String {
        guard language != .english else { return original }
        let notes: [String: [DesktopLanguage: String]] = [
            "0.1.169": [.norwegian: "Språkvalget gjelder nå i hele skrivebordsappen.",
                        .spanish: "El idioma elegido se aplica ahora a toda la aplicación de escritorio."],
            "0.1.168": [.norwegian: "Kombiner frihåndstegninger, piler, diagrammer og roterbare 3D-modeller i chat og ⌘K.",
                        .spanish: "Combina dibujos, flechas, gráficos y modelos 3D que puedes girar en el chat y ⌘K."],
            "0.1.167": [.norwegian: "Viser interaktive diagrammer, nøkkeltall, trinn og tabeller i chat og ⌘K, også i lagrede samtaler.",
                        .spanish: "Añade gráficos interactivos, métricas, pasos y tablas al chat y a ⌘K, también en conversaciones guardadas."],
            "0.1.166": [.norwegian: "Viser de nyeste bildene først og målt ressursbruk på like store VM-kort. Legger til chatmeny og navneendring i sanntid, forenkler skrivefeltet og fjerner logobakgrunnen.",
                        .spanish: "Muestra primero las fotos más recientes y el uso real en tarjetas de máquinas virtuales uniformes. Añade un menú y cambio de nombre en tiempo real a los chats, simplifica el editor y elimina el fondo del logotipo."],
            "0.1.165": [.norwegian: "Legger til Markdown-svar, kompakte bilder i chatten og tre temaer med matchende nettleserpekere.",
                        .spanish: "Añade respuestas en Markdown, imágenes compactas en el chat y tres temas con cursores a juego."],
            "0.1.164": [.norwegian: "Legger til påminnelser i E-post, vertsdetaljer og en lysende peker i delte nettleserøkter.",
                        .spanish: "Añade recordatorios de correo, detalles del servidor y un cursor iluminado en las vistas compartidas del navegador."],
            "0.1.163": [.norwegian: "Retter visning av bilder og delte nettleserøkter i sanntid på tvers av enheter.",
                        .spanish: "Corrige las imágenes del chat y las vistas del navegador compartidas en tiempo real entre dispositivos."],
            "0.1.161": [.norwegian: "Legger til samlet AI-rutesøk, private bildevisninger med en gang, trygge vertshandlinger og e-postreaksjoner.", .spanish: "Añade búsqueda unificada de rutas con IA, vistas previas privadas instantáneas, acciones seguras para hosts y reacciones de correo."],
            "0.1.162": [.norwegian: "Legger til direkte nettleserforhåndsvisninger og gjenoppretter delte bildeforhåndsvisninger etter tilkobling på nytt.", .spanish: "Añade vistas previas del navegador en tiempo real y restaura las imágenes compartidas al reconectarse."],
            "0.1.160": [.norwegian: "Fjerner de overflødige versjonskortene for installert og nyeste på Oppdateringer.", .spanish: "Elimina las tarjetas redundantes de versión instalada y más reciente en Actualizaciones."],
            "0.1.159": [.norwegian: "Legger til språkvalg på norsk, engelsk og spansk, med oversatt oppdateringshistorikk.", .spanish: "Añade selección de idioma en noruego, inglés y español, con el historial de actualizaciones traducido."],
            "0.1.158": [.norwegian: "Ser etter oppdateringer når siden åpnes og hvert femte minutt, med tydeligere versjonshistorikk og datoer.", .spanish: "Busca actualizaciones al abrir la página y cada cinco minutos, con un historial de versiones y fechas más claros."],
            "0.1.157": [.norwegian: "Forbedrer lasting av bildegalleriet og oppdateringssiden.", .spanish: "Mejora la carga de la galería de imágenes y la página de actualizaciones."],
            "0.1.156": [.norwegian: "Legger til versjonshistorikk og en bekreftelsesindikator når appen er oppdatert.", .spanish: "Añade un historial de versiones y un indicador de verificación cuando la aplicación está actualizada."],
            "0.1.155": [.norwegian: "Starter appen automatisk på nytt etter installasjon av oppdateringer og forenkler oppdateringsstatusen.", .spanish: "Reinicia automáticamente la aplicación tras instalar actualizaciones y simplifica su estado."],
            "0.1.154": [.norwegian: "Retter VM-oversikten for valgte organisasjonsarbeidsområder.", .spanish: "Corrige el inventario de máquinas virtuales en los espacios de trabajo de organizaciones seleccionados."],
            "0.1.153": [.norwegian: "Retter VM-oversikten for valgte organisasjonsarbeidsområder.", .spanish: "Corrige el inventario de máquinas virtuales en los espacios de trabajo de organizaciones seleccionados."],
            "0.1.152": [.norwegian: "Forbedrer valg av organisasjonsarbeidsområde og VM-oversikten.", .spanish: "Mejora la selección del espacio de trabajo de la organización y el inventario de máquinas virtuales."],
            "0.1.151": [.norwegian: "Forbedrer bytte av arbeidsområde for delte organisasjonsressurser.", .spanish: "Mejora el cambio de espacio de trabajo para recursos compartidos de la organización."],
            "0.1.150": [.norwegian: "Legger til VM-oppdagelse og telling på tvers av arbeidsområder.", .spanish: "Añade la detección y el recuento de máquinas virtuales en distintos espacios de trabajo."],
            "0.1.149": [.norwegian: "Forbedrer lasting av VM-er i organisasjonsarbeidsområder.", .spanish: "Mejora la carga de máquinas virtuales en los espacios de trabajo de organizaciones."],
            "0.1.148": [.norwegian: "Legger til infrastruktursøk på tvers av verter, VM-er, adresser og systemdetaljer.", .spanish: "Añade búsqueda de infraestructura en hosts, máquinas virtuales, direcciones y detalles del sistema."],
            "0.1.147": [.norwegian: "Legger til server- og VM-navigasjon under Infrastruktur.", .spanish: "Añade navegación de servidores y máquinas virtuales en Infraestructura."],
            "0.1.146": [.norwegian: "Forbedrer konsolloppsettet for Infrastruktur og navigasjon mellom verter.", .spanish: "Mejora la consola de Infraestructura y la navegación entre hosts."],
            "0.1.145": [.norwegian: "Legger til navigasjon for tidligere chatter og forbedrer gjenoppretting av chatter.", .spanish: "Añade navegación por chats anteriores y mejora su recuperación."],
            "0.1.144": [.norwegian: "Forbedrer responsiv sidestil på hele nettstedet.", .spanish: "Mejora los estilos adaptables de las páginas de todo el sitio."],
            "0.1.143": [.norwegian: "Forbedrer mobilstil for AI-arbeidsområdet.", .spanish: "Mejora los estilos móviles del espacio de trabajo de IA."],
            "0.1.142": [.norwegian: "Forbedrer lasting av tidligere chatter og håndtering av kontosesjoner.", .spanish: "Mejora la carga de chats anteriores y la gestión de sesiones de cuenta."],
            "0.1.141": [.norwegian: "Legger til tidligere chatter slik at du kan åpne eldre samtaler igjen.", .spanish: "Añade chats anteriores para que puedas volver a abrir conversaciones pasadas."],
            "0.1.140": [.norwegian: "Åpner serverkonsoller i en fokusert visning over hele siden.", .spanish: "Abre las consolas del servidor en una vista enfocada a página completa."],
            "0.1.139": [.norwegian: "Fjerner ubrukte innstillinger for endepunkter og fjernstyring.", .spanish: "Elimina los ajustes de endpoints y control remoto que ya no se usan."],
            "0.1.138": [.norwegian: "Forbedrer VM-tilgang på tvers av personlige arbeidsområder og organisasjoner.", .spanish: "Mejora el acceso a máquinas virtuales en espacios personales y de organizaciones."],
            "0.1.137": [.norwegian: "Introduserer Infrastruktur-navigasjon for servere og virtuelle maskiner.", .spanish: "Introduce la navegación de Infraestructura para servidores y máquinas virtuales."],
            "0.1.136": [.norwegian: "Gjenoppretter gallerinavigasjon og rulling.", .spanish: "Restaura la navegación y el desplazamiento de la galería."],
            "0.1.135": [.norwegian: "Signerer og tilpasser bildebiblioteket for skrivebordet.", .spanish: "Firma y adapta la biblioteca de fotos de escritorio."],
            "0.1.133": [.norwegian: "Legger til notarization i oppdateringer av skrivebordsappen.", .spanish: "Añade notarización a las actualizaciones de la aplicación de escritorio."],
            "0.1.130": [.norwegian: "Publiserer skrivebordsoppdateringer gjennom oppdateringstjenesten i produksjon.", .spanish: "Publica actualizaciones de escritorio mediante el servicio de actualizaciones de producción."],
            "0.1.129": [.norwegian: "Betaversjon.", .spanish: "Versión beta."],
            "0.1.2": [.norwegian: "Alfaversjon.", .spanish: "Versión alfa."],
        ]
        return notes[version]?[language] ?? original
    }
}

struct DesktopLanguageButton: View {
    @Environment(\.desktopTheme) private var theme
    let language: DesktopLanguage
    let isSelected: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if compact {
                    Text(language.flag)
                        .font(.system(size: 13))
                        .frame(width: 32, height: 24)
                } else {
                    HStack(spacing: 8) {
                        Text(language.flag)
                            .font(.system(size: 15))
                        Text(language.name)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                }
            }
                .background(isSelected ? theme.accentSoft : theme.field, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isSelected ? theme.accent.opacity(0.7) : theme.divider, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(language.name)
        .accessibilityLabel(language.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension Locale {
    // Fixed interface labels passed as String bypass SwiftUI's LocalizedStringKey overload.
    // Use the same catalog as literal labels, with an explicit locale for live switching.
    private static let desktopCatalogs: [String: Bundle] = {
        var result: [String: Bundle] = [:]
        for language in DesktopLanguage.allCases {
            if let path = Bundle.module.path(forResource: language.rawValue, ofType: "lproj") {
                result[language.rawValue] = Bundle(path: path)
            }
        }
        return result
    }()

    func desktopText(_ source: String) -> String {
        guard !source.isEmpty, let code = language.languageCode?.identifier,
              code != "en", let catalog = Self.desktopCatalogs[code] else { return source }
        return catalog.localizedString(forKey: source, value: source, table: nil)
    }
}
