import Foundation

/// Rough nutrition per 100 g for common ingredients, built into the app: no lookup ever goes online.
/// Values rounded from USDA FoodData Central (SR Legacy / Foundation Foods, public domain) and the German
/// nutrient tables (BLS) where German products differ. Meant for "grob geschätzt", not for diets.
enum NutritionData {
    typealias N = RecipeParser.Nutrient
    static let foods: [N] = [
        // Getreide, Backen
        N(keys: ["vollkornmehl", "dinkelmehl"], kcal: 340, p: 13, c: 64, f: 2.5, spoon: 10),
        N(keys: ["stärke", "speisestärke", "maisstärke"], kcal: 380, p: 0.3, c: 91, f: 0.1, spoon: 10),
        N(keys: ["sahnesteif"], kcal: 370, p: 0, c: 92, f: 0, piece: 8),
        N(keys: ["hafermehl", "oat flour"], kcal: 380, p: 13, c: 62, f: 7, spoon: 8),
        N(keys: ["proteinpulver", "eiweißpulver", "protein powder", "whey"], kcal: 380, p: 75, c: 8, f: 6, spoon: 10),
        N(keys: ["backpulver", "natron"], kcal: 50, p: 0, c: 25, f: 0, piece: 15),
        N(keys: ["hefe"], kcal: 105, p: 12, c: 11, f: 1.5, piece: 42),
        N(keys: ["couscous", "bulgur"], kcal: 360, p: 12, c: 72, f: 1.2),
        N(keys: ["quinoa"], kcal: 370, p: 14, c: 64, f: 6),
        N(keys: ["reispapier", "reisblätter"], kcal: 340, p: 1, c: 83, f: 0.2, piece: 10),
        N(keys: ["paniermehl", "semmelbrösel"], kcal: 360, p: 12, c: 72, f: 3),
        N(keys: ["blätterteig"], kcal: 400, p: 6, c: 36, f: 26, piece: 275),
        N(keys: ["tortilla", "wrap"], kcal: 300, p: 8, c: 50, f: 7, piece: 60),
        N(keys: ["puderzucker", "rohrzucker", "brauner zucker"], kcal: 395, p: 0, c: 99, f: 0, spoon: 12),
        N(keys: ["vanillezucker"], kcal: 395, p: 0, c: 99, f: 0, piece: 8),
        N(keys: ["ahornsirup", "sirup", "agavendicksaft"], kcal: 260, p: 0, c: 67, f: 0, spoon: 20),
        N(keys: ["marmelade", "konfitüre"], kcal: 250, p: 0.4, c: 60, f: 0.1),
        N(keys: ["kakao"], kcal: 230, p: 20, c: 58, f: 14, spoon: 8),
        N(keys: ["kuvertüre", "zartbitter", "zartbitterschokolade", "dark chocolate"], kcal: 550, p: 7, c: 46, f: 35),
        N(keys: ["rosinen"], kcal: 300, p: 3, c: 79, f: 0.5),
        // Milchprodukte
        N(keys: ["frischkäse"], kcal: 250, p: 6, c: 4, f: 24),
        N(keys: ["mascarpone"], kcal: 430, p: 4.6, c: 4, f: 44),
        N(keys: ["ricotta"], kcal: 150, p: 11, c: 3, f: 10),
        N(keys: ["skyr", "magerquark"], kcal: 65, p: 11, c: 4, f: 0.2),
        N(keys: ["griechischer joghurt"], kcal: 120, p: 5, c: 4, f: 10),
        N(keys: ["buttermilch"], kcal: 38, p: 3.5, c: 4, f: 0.5),
        N(keys: ["kondensmilch"], kcal: 320, p: 8, c: 55, f: 8),
        N(keys: ["hafermilch", "haferdrink"], kcal: 45, p: 0.5, c: 7, f: 1.5),
        N(keys: ["sojamilch", "sojadrink"], kcal: 40, p: 3.3, c: 2, f: 1.8),
        N(keys: ["halloumi"], kcal: 320, p: 22, c: 2, f: 25, piece: 225),
        N(keys: ["bergkäse", "gruyère", "pecorino"], kcal: 410, p: 28, c: 0, f: 33),
        N(keys: ["mandelmilch", "mandeldrink"], kcal: 25, p: 0.6, c: 2, f: 1.5),
        N(keys: ["schlagcreme"], kcal: 250, p: 1, c: 8, f: 24),
        N(keys: ["margarine"], kcal: 720, p: 0.2, c: 0.5, f: 80, spoon: 12),
        N(keys: ["eigelb"], kcal: 322, p: 16, c: 3.6, f: 27, piece: 18),
        // Fleisch, Fisch (roh)
        N(keys: ["hähnchenbrust", "hühnerbrust", "hühnchenbrust", "putenbrust", "chicken breast"], kcal: 110, p: 23, c: 0, f: 1.5, piece: 150),
        N(keys: ["schinken", "kochschinken"], kcal: 120, p: 20, c: 1, f: 4, piece: 25),
        N(keys: ["salami", "chorizo"], kcal: 400, p: 22, c: 1, f: 34),
        N(keys: ["wurst", "würstchen", "bratwurst"], kcal: 290, p: 13, c: 1, f: 26, piece: 100),
        N(keys: ["lamm"], kcal: 205, p: 19, c: 0, f: 14),
        N(keys: ["kabeljau", "seelachs", "dorsch", "fisch"], kcal: 82, p: 18, c: 0, f: 0.7, piece: 150),
        N(keys: ["forelle"], kcal: 140, p: 20, c: 0, f: 6, piece: 150),
        // Gemüse, Obst
        N(keys: ["gurke"], kcal: 15, p: 0.7, c: 3.6, f: 0.1, piece: 400),
        N(keys: ["salat", "rucola", "feldsalat", "eisberg"], kcal: 15, p: 1.4, c: 2.9, f: 0.2, piece: 300),
        N(keys: ["lauch", "porree"], kcal: 31, p: 1.5, c: 7, f: 0.3, piece: 200),
        N(keys: ["frühlingszwiebel"], kcal: 32, p: 1.8, c: 7, f: 0.2, piece: 15),
        N(keys: ["sellerie"], kcal: 16, p: 0.7, c: 3, f: 0.2, piece: 40),
        N(keys: ["kürbis", "hokkaido", "butternut"], kcal: 26, p: 1, c: 6.5, f: 0.1),
        N(keys: ["süßkartoffel"], kcal: 86, p: 1.6, c: 20, f: 0.1, piece: 250),
        N(keys: ["blumenkohl"], kcal: 25, p: 1.9, c: 5, f: 0.3),
        N(keys: ["rosenkohl", "kohl", "wirsing", "weißkohl", "rotkohl"], kcal: 30, p: 2, c: 6, f: 0.2),
        N(keys: ["erbsen"], kcal: 81, p: 5.4, c: 14, f: 0.4),
        N(keys: ["grüne bohnen", "lange bohnen"], kcal: 31, p: 1.8, c: 7, f: 0.2),
        N(keys: ["spargel"], kcal: 20, p: 2.2, c: 3.9, f: 0.1),
        N(keys: ["rote bete"], kcal: 43, p: 1.6, c: 10, f: 0.2, piece: 150),
        N(keys: ["radicchio", "chicorée"], kcal: 23, p: 1.4, c: 4.5, f: 0.3, piece: 300),
        N(keys: ["granatapfel"], kcal: 83, p: 1.7, c: 19, f: 1.2, piece: 160),
        N(keys: ["ingwer"], kcal: 80, p: 1.8, c: 18, f: 0.8, piece: 20),
        N(keys: ["chili"], kcal: 40, p: 1.9, c: 9, f: 0.4, piece: 10),
        N(keys: ["oliven"], kcal: 145, p: 1, c: 4, f: 15),
        N(keys: ["birne"], kcal: 57, p: 0.4, c: 15, f: 0.1, piece: 170),
        N(keys: ["orange", "mandarine", "clementine"], kcal: 47, p: 0.9, c: 12, f: 0.1, piece: 150),
        N(keys: ["beeren", "erdbeere", "himbeere", "heidelbeere", "blaubeere"], kcal: 40, p: 0.8, c: 9, f: 0.4),
        N(keys: ["kirsche"], kcal: 63, p: 1, c: 16, f: 0.2),
        N(keys: ["mango"], kcal: 60, p: 0.8, c: 15, f: 0.4, piece: 300),
        N(keys: ["ananas"], kcal: 50, p: 0.5, c: 13, f: 0.1),
        N(keys: ["datteln"], kcal: 280, p: 2.5, c: 75, f: 0.4, piece: 8),
        // Nüsse, Saaten, Hülsen
        N(keys: ["erdnuss", "erdnüsse"], kcal: 590, p: 25, c: 16, f: 50),
        N(keys: ["nussbutter", "nussmus", "erdnussbutter", "erdnussmus", "mandelmus", "mandelbutter", "cashewmus",
                 "nut butter", "peanut butter", "almond butter"], kcal: 610, p: 22, c: 18, f: 50, spoon: 16),
        N(keys: ["haselnüsse", "haselnuss"], kcal: 630, p: 15, c: 17, f: 61),
        N(keys: ["walnusskerne", "walnuss", "walnüsse"], kcal: 655, p: 15, c: 14, f: 65),
        N(keys: ["maronen", "esskastanie", "kastanie"], kcal: 175, p: 2.5, c: 36, f: 2, piece: 10),
        N(keys: ["sesam", "tahini"], kcal: 590, p: 18, c: 23, f: 50),
        N(keys: ["chiasamen", "leinsamen"], kcal: 500, p: 17, c: 40, f: 32),
        N(keys: ["kokosraspeln"], kcal: 660, p: 7, c: 24, f: 65),
        // Saucen, Würzen
        N(keys: ["sojasauce", "sojasoße"], kcal: 55, p: 8, c: 5, f: 0.1),
        N(keys: ["fischsauce", "fischsoße"], kcal: 35, p: 5, c: 4, f: 0),
        N(keys: ["austernsauce", "austernsoße"], kcal: 50, p: 1.4, c: 11, f: 0.3),
        N(keys: ["currypaste"], kcal: 110, p: 2.5, c: 13, f: 5),
        N(keys: ["tomatenmark"], kcal: 80, p: 4.5, c: 15, f: 0.5),
        N(keys: ["mayonnaise", "mayo"], kcal: 680, p: 1, c: 1, f: 75),
        N(keys: ["ketchup"], kcal: 110, p: 1.2, c: 26, f: 0.1),
        N(keys: ["senf"], kcal: 70, p: 4, c: 6, f: 4),
        N(keys: ["pesto"], kcal: 450, p: 5, c: 6, f: 45),
        N(keys: ["brühe", "fond", "gemüsebrühe"], kcal: 5, p: 0.3, c: 0.5, f: 0.2),
        N(keys: ["essig", "apfelessig", "apfelcideressig"], kcal: 25, p: 0, c: 1, f: 0),
        N(keys: ["balsamico"], kcal: 90, p: 0.5, c: 17, f: 0),
        N(keys: ["zimt", "vanille", "muskat", "nelken", "sternanis", "kardamom", "pfeffer", "salz", "paprikapulver", "curry", "kreuzkümmel", "oregano", "basilikum", "petersilie", "schnittlauch", "thymian", "rosmarin", "dill", "koriander", "zitronenabrieb"], kcal: 0, p: 0, c: 0, f: 0, piece: 1),
        // Getränke, Alkohol
        N(keys: ["apfelsaft", "orangensaft", "saft"], kcal: 45, p: 0.1, c: 11, f: 0.1),
        N(keys: ["wein", "weißwein", "rotwein"], kcal: 83, p: 0.1, c: 2.6, f: 0),
        N(keys: ["bier"], kcal: 43, p: 0.5, c: 3.6, f: 0),
        N(keys: ["rum", "wodka", "kornbrand", "schnaps", "weinbrand", "brandy", "whisky", "gin"], kcal: 230, p: 0, c: 0, f: 0),
        N(keys: ["likör", "amaretto", "eierlikör"], kcal: 320, p: 0, c: 35, f: 0),
        N(keys: ["kaffee", "espresso", "tee", "wasser"], kcal: 1, p: 0.1, c: 0, f: 0),
    ]
}

extension NutritionData {
    static let unitWords: [String: String] = [
        "liter": "l", "litre": "l", "l": "l", "ml": "ml", "g": "g", "gramm": "g", "kg": "kg",
        "el": "el", "tl": "tl", "esslöffel": "el", "teelöffel": "tl", "prise": "prise", "becher": "becher",
        "dose": "dose", "dosen": "dose", "tasse": "tasse", "tassen": "tasse", "pck": "pck", "päckchen": "pck",
        "stange": "stange", "stangen": "stange", "zehe": "zehe", "zehen": "zehe", "scheibe": "scheibe", "scheiben": "scheibe",
        "bund": "bund", "handvoll": "handvoll",
        "tbsp": "tbsp", "tablespoon": "tbsp", "tablespoons": "tbsp", "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp",
        "cup": "cup", "cups": "cup", "lb": "lb", "lbs": "lb", "pound": "lb", "pounds": "lb", "oz": "oz", "ounce": "oz",
        "ounces": "oz", "clove": "clove", "cloves": "clove", "stick": "stick", "sticks": "stick",
    ]

    /// English ingredient words → the German keys of the table.
    static let english: [(String, String)] = [
        ("brown sugar", "brauner zucker"), ("sugar", "zucker"), ("flour", "mehl"), ("cornstarch", "speisestärke"),
        ("butter", "butter"), ("olive oil", "olivenöl"), ("oil", "öl"), ("milk", "milch"), ("cream cheese", "frischkäse"),
        ("heavy cream", "sahne"), ("cream", "sahne"), ("yogurt", "joghurt"), ("cheese", "käse"), ("egg", "ei"),
        ("ground pork", "hackfleisch"), ("ground beef", "hackfleisch"), ("pork", "schwein"), ("beef", "rind"),
        ("chicken", "hähnchen"), ("bacon", "speck"), ("salmon", "lachs"), ("shrimp", "garnele"), ("tofu", "tofu"),
        ("garlic", "knoblauch"), ("onion", "zwiebel"), ("shallot", "zwiebel"), ("bell pepper", "paprika"),
        ("chili", "chili"), ("tomato", "tomate"), ("potato", "kartoffel"), ("carrot", "möhre"), ("rice", "reis"),
        ("noodle", "nudel"), ("pasta", "nudel"), ("beans", "grüne bohnen"), ("pineapple", "ananas"), ("apple", "apfel"),
        ("lemon", "zitrone"), ("lime", "limette"), ("banana", "banane"), ("soy sauce", "sojasauce"), ("wine", "wein"),
        ("honey", "honig"), ("vanilla", "vanille"), ("cinnamon", "zimt"), ("baking soda", "natron"),
        ("baking powder", "backpulver"), ("chocolate", "schokolade"), ("cocoa", "kakao"), ("oats", "haferflocken"),
        ("peanut", "erdnuss"), ("almond", "mandeln"), ("coconut milk", "kokosmilch"), ("ketchup", "ketchup"),
        ("vinegar", "essig"), ("salt", "salz"), ("pepper", "pfeffer"), ("basil", "basilikum"), ("tea", "tee"),
        ("water", "wasser"), ("stock", "brühe"), ("broth", "brühe"), ("rum", "rum"),
    ]

    /// Pulls a unit out of the name ("2 | Liter Apfelsaft", "2 | tbsp oil") and maps English names to German keys.
    static func normalized(_ i: RecipeIngredient) -> RecipeIngredient {
        var out = i
        var name = i.name.lowercased().trimmingCharacters(in: .whitespaces)
        if (out.unit ?? "").isEmpty, let first = name.split(separator: " ").first.map(String.init),
           let unit = unitWords[first.trimmingCharacters(in: CharacterSet(charactersIn: "."))] {
            out.unit = unit
            name = String(name.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
        }
        let isGerman = RecipeParser.table.contains { n in n.keys.contains { name.contains($0) && $0.count > 3 } }
        if !isGerman, let hit = english.first(where: { name.contains($0.0) }) { name = hit.1 + " " + name }
        out.name = name
        return out
    }
}

public extension Recipe {
    /// Values from the source, otherwise a rough estimate from the ingredients (built-in table, offline).
    var displayMacros: Macros? {
        let estimate = RecipeParser.estimateMacros(ingredients, servings: servings)
        if let m = macros, !m.estimated, m.isPlausible(comparedTo: estimate) { return m }
        return estimate ?? macros
    }
}

extension Macros {
    /// Recipe sites sometimes publish broken values: calories without any macros, macros with more energy than
    /// the calories, or almost no fat despite a block of butter.
    func isPlausible(comparedTo estimate: Macros?) -> Bool {
        if kcal > 20, protein + carbs + fat == 0 { return false }
        if 4 * protein + 4 * carbs + 9 * fat > kcal * 1.4 + 20 { return false }
        if let e = estimate, e.fat >= 5, fat < e.fat / 4 { return false }
        return true
    }
}
