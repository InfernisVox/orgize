import Foundation
import Testing
@testable import OrguysCore

struct RecipeGalleryTests {
    let html = """
    <script type="application/ld+json">{"@type":"Recipe","name":"Kürbis Carbonara",
      "image":["https://www.example.org/wp-content/uploads/2019/09/carbonara-3.jpg",
               "https://www.example.org/wp-content/uploads/2019/09/carbonara-3-500x500.jpg"],
      "recipeInstructions":[{"@type":"HowToStep","text":"Kochen","image":"https://www.example.org/wp-content/uploads/2019/09/step-1.jpg"}]}</script>
    <img src="https://img.example.org/spai/q_glossy/www.example.org/wp-content/uploads/2019/09/carbonara-2-700x1050.jpg">
    <img data-src="https://i0.wp.com/www.example.org/wp-content/uploads/2019/09/carbonara-3.jpg?resize=800%2C530&#038;ssl=1">
    <img src="https://www.example.org/wp-content/uploads/2019/09/other-150x150.jpg">
    <img src="https://www.example.org/wp-content/uploads/2026/03/sidebar-700x467.jpg">
    <img src="https://www.example.org/wp-content/uploads/2019/09/site-logo.png">
    """

    @Test func findsStepAndPagePhotosWithoutTheMainOne() {
        let urls = RecipeParser.galleryURLs(html: html, url: URL(string: "https://www.example.org/carbonara/"))
        #expect(urls.map(\.lastPathComponent) == ["step-1.jpg", "carbonara-2-700x1050.jpg"])
    }

    @Test func sizeVariantsShareAKey() {
        let a = RecipeParser.photoKey(URL(string: "https://www.example.org/wp-content/uploads/2019/09/carbonara-3.jpg")!)
        let b = RecipeParser.photoKey(URL(string: "https://i0.wp.com/www.example.org/wp-content/uploads/2019/09/carbonara-3-480x270.jpg?ssl=1")!)
        #expect(a == b)
        let c1 = RecipeParser.photoKey(URL(string: "https://img.chefkoch-cdn.de/rezepte/123456/bilder/111/crop-960x720/name.jpg")!)
        let c2 = RecipeParser.photoKey(URL(string: "https://img.chefkoch-cdn.de/rezepte/123456/bilder/222/crop-960x720/name.jpg")!)
        #expect(c1 != c2)
    }

    @Test func thumbnails() {
        #expect(RecipeParser.isThumbnail("x/a-150x150.jpg"))
        #expect(RecipeParser.isThumbnail("x/a.jpg?resize=380%2c380"))
        #expect(!RecipeParser.isThumbnail("x/a-700x1050.jpg"))
        #expect(!RecipeParser.isThumbnail("x/a.jpg"))
    }
}
