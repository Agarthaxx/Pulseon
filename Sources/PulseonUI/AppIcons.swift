import SwiftUI

/// Comment `PulseonUI` obtient l'icône d'une app sans jamais connaître AppKit.
///
/// **C'est le corollaire de la règle « rien d'AppKit ici ».** Une icône
/// d'application se lit avec `NSWorkspace` sur macOS et `UIImage` sur iOS ;
/// aucun des deux ne compile sur l'autre plateforme. Les vues ne peuvent donc
/// pas aller chercher l'icône elles-mêmes — elles reçoivent une fonction qui
/// sait le faire, et chaque plateforme fournit la sienne.
///
/// **Rendre nil est une vraie réponse, pas un échec à cacher** : une app
/// désinstallée n'a plus d'icône, et une app de la télé sans logo connu n'en a
/// jamais eu côté Mac. La vue affiche alors le nom seul, jamais un carré vide.
public struct AppIconSource {
    /// Isolée au fil principal, parce que sa seule implémentation réelle
    /// interroge `NSWorkspace`, qui y vit. C'est gratuit ici : le corps d'une
    /// `View` est déjà isolé au fil principal, donc les vues l'appellent sans
    /// rien signer de plus.
    private let resolve: @MainActor (String) -> Image?

    public init(_ resolve: @escaping @MainActor (String) -> Image?) {
        self.resolve = resolve
    }

    @MainActor public func icon(for app: String) -> Image? { resolve(app) }

    /// Le défaut : aucune icône. C'est ce que voit une preview ou un test qui
    /// n'en fournit pas, et l'écran reste lisible.
    ///
    /// Calculé à chaque appel plutôt que rangé dans un `static let` : une
    /// constante globale d'un type non-`Sendable` est refusée en concurrence
    /// stricte, et rendre `AppIconSource` `Sendable` obligerait à promettre que
    /// la fonction de résolution l'est — or elle touche `NSWorkspace`, qui vit
    /// sur le fil principal.
    public static var unavailable: AppIconSource { AppIconSource { _ in nil } }
}

private struct AppIconSourceKey: EnvironmentKey {
    static var defaultValue: AppIconSource { .unavailable }
}

extension EnvironmentValues {
    /// Passe par l'environnement plutôt que de descendre en paramètre : les
    /// lignes qui affichent des icônes sont imbriquées loin sous le dashboard,
    /// et les traverser toutes avec un argument de plus rendrait chaque vue
    /// intermédiaire dépendante d'une chose qu'elle n'utilise pas.
    public var appIcons: AppIconSource {
        get { self[AppIconSourceKey.self] }
        set { self[AppIconSourceKey.self] = newValue }
    }
}
