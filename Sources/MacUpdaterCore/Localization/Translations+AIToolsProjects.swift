import Foundation

/// English for the AI Tools section: project folders and the skill folders of more agents.
extension Translations {
    static let aiToolsProjects: [String: String] = [
        "Skille z projektów": "Skills from projects",
        "Czytam tylko katalogi, które tu dodasz: skille w .agents, .claude, .gemini i .cursor oraz plik skills-lock.json. Projektów w podkatalogach nie szukam i niczego w projekcie nie zmieniam. Lokalizacje chronione (Dokumenty, Biurko, Pobrane, iCloud) odrzucam.":
            "I read only the directories you add here: the skills in .agents, .claude, .gemini and .cursor and the file skills-lock.json. I don't search subdirectories for projects and I change nothing in a project. I refuse protected locations (Documents, Desktop, Downloads, iCloud).",
        "Ten katalog leży w lokalizacji chronionej, więc go nie przeczytam.":
            "This folder is in a protected location, so I won't read it.",
    ]
}
