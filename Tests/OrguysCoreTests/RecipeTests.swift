import Foundation
import Testing
@testable import OrguysCore

@Suite struct RecipeTests {
    @Test func parsesJSONLDRecipe() throws {
        let html = """
        <html><head><script type="application/ld+json">
        {"@context":"https://schema.org","@graph":[{"@type":"WebPage"},{"@type":"Recipe","name":"Spaghetti Carbonara",
         "image":["https://img.example.com/c.jpg"],"recipeYield":"4 Portionen","prepTime":"PT10M","cookTime":"PT15M","totalTime":"PT25M",
         "recipeIngredient":["400 g Spaghetti","150 g Speck","3 Eier","50 g Parmesan","1 Prise Salz"],
         "recipeInstructions":[{"@type":"HowToStep","text":"Nun die Spaghetti in Salzwasser kochen. Danach abgießen."},
                               {"@type":"HowToStep","text":"Speck anbraten. Eier mit Parmesan verrühren. Alles vermengen. Guten Appetit!"}]}]}
        </script></head></html>
        """
        let page = try RecipeParser.parse(html: html, url: URL(string: "https://www.chefkoch.de/rezepte/1/x.html"))
        let r = page.recipe
        #expect(r.title == "Spaghetti Carbonara")
        #expect(r.servings == 4)
        #expect(r.totalMinutes == 25)
        #expect(r.ingredients.count == 5)
        #expect(r.ingredients[0].amount == 400 && r.ingredients[0].unit == "g" && r.ingredients[0].name == "Spaghetti")
        #expect(!r.steps.contains { $0.text.lowercased().contains("appetit") })
        #expect(r.steps.first?.text.hasPrefix("Die Spaghetti") == true)
        #expect(page.imageURL?.absoluteString == "https://img.example.com/c.jpg")
        let m = try #require(r.macros)
        #expect(m.estimated && m.kcal > 400 && m.kcal < 1200)
        #expect(r.sourceHost == "chefkoch.de")
    }

    @Test func parsesIngredientsAndDurations() {
        let a = RecipeParser.parseIngredient("1 ½ EL Olivenöl")
        #expect(a.amount == 1.5 && a.unit == "EL" && a.name == "Olivenöl")
        let b = RecipeParser.parseIngredient("2 Zwiebel(n), gewürfelt")
        #expect(b.amount == 2 && b.unit == nil && b.name == "Zwiebeln")
        #expect(RecipeParser.minutes("PT1H30M") == 90)
        #expect(RecipeParser.minutes("P0DT0H20M") == 20)
    }

    @Test func parsesPlainText() {
        let r = RecipeParser.parse(text: "Pfannkuchen\nZutaten\n200 g Mehl\n2 Eier\n300 ml Milch\nZubereitung\nAlles verrühren. In der Pfanne ausbacken.")
        #expect(r.title == "Pfannkuchen")
        #expect(r.ingredients.count == 3)
        #expect(r.steps.count >= 1)
    }

    @Test func migratesTasksIntoProjects() throws {
        var d = AppData()
        let parent = TaskItem(title: "A")
        var child = TaskItem(title: "B"); child.parentID = parent.id
        d.tasks = [parent, child]
        let data = try JSONEncoder().encode(d)
        let back = try JSONDecoder().decode(AppData.self, from: data)
        #expect(back.projects.count == 1)
        #expect(back.tasks.allSatisfy { $0.projectID == back.projects[0].id })
    }

    @Test func clusterLayoutIsDeterministic() {
        let ids = (0..<20).map { _ in UUID() }
        let nodes = ids.enumerated().map { ClusterLayout.Node(id: $1, group: $0 % 2) }
        let edges = zip(ids, ids.dropFirst()).map { ($0, $1) }
        let a = ClusterLayout.layout(nodes: nodes, edges: edges, groups: 2)
        let b = ClusterLayout.layout(nodes: nodes, edges: edges, groups: 2)
        #expect(a.count == 20)
        #expect(a[ids[3]] == b[ids[3]])
        // Really 3D: depth varies, and the whole thing is centred.
        #expect(Set(a.values.map { Int($0.z / 10) }).count > 2)
        #expect(abs(a.values.map(\.x).reduce(0, +)) < 1)
    }
}
