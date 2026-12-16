#!/usr/bin/env python3
"""Writes Metadata.appintents for "Zu Orgize hinzufügen" and the Siri action "Aufgabe in Orgize anlegen".

Xcode normally generates this with appintentsmetadataprocessor, which the Command Line
Tools do not ship. The format mirrors what Xcode 27 emits for a simple AppIntent with
one String parameter and one App Shortcut.
Usage: make-intents-metadata.py <App.app/Contents/Resources>
"""
import json, os, sys

def s(text):
    return {"alternatives": [], "key": text}

AVAIL = {"LNPlatformNameWildcard": {"introducedVersion": "*"}}
STRING = {"primitive": {"wrapper": {"typeIdentifier": 0}}}

action = {
    "actionConfiguration": {"actionSummary": {"wrapper": {
        "otherParameterIdentifiers": [],
        "summaryString": {"formatString": "${text} zu Orgize hinzufügen", "parameterIdentifiers": ["text"]},
    }}},
    "assistantDefinedSchemas": [],
    "assistantDefinedSchemaTraits": [],
    "authenticationPolicy": 0,
    "availabilityAnnotations": AVAIL,
    "descriptionMetadata": {
        "descriptionText": s("Legt Text als Notiz im Orgize-Eingang ab. Aufgaben darin werden als Knoten vorgeschlagen."),
        "searchKeywords": [s("orgize"), s("notiz"), s("aufgabe"), s("todo"), s("einkauf")],
    },
    "effectiveBundleIdentifiers": [],
    "fullyQualifiedTypeName": "Orgize.AddToOrgizeIntent",
    "identifier": "AddToOrgizeIntent",
    "isAuthPolExplicit": False,
    "isDiscoverable": True,
    "mangledTypeName": "6Orgize17AddToOrgizeIntentV",
    "mangledTypeNameByBundleIdentifier": {},
    "mangledTypeNameByBundleIdentifierV2": {},
    "mangledTypeNameV2": "6Orgize17AddToOrgizeIntentV",
    "openAppWhenRun": False,
    "outputFlags": 0,
    "parameters": [{
        "capabilities": 0,
        "dynamicOptionsSupport": 0,
        "inputConnectionBehavior": 0,
        "isInput": False,
        "isOptional": False,
        "name": "text",
        "resolvableInputTypes": [{"kindValue": 0, "valueType": STRING}],
        "title": s("Text"),
        "typeSpecificMetadata": [],
        "valueType": STRING,
    }],
    "presentationStyle": 0,
    "requiredCapabilities": [],
    "supportedModes": 2,
    "systemProtocolMetadata": [],
    "systemProtocolMetadataV2": [],
    "systemProtocols": [],
    "title": s("Zu Orgize hinzufügen"),
    "typeSpecificMetadata": [],
    "visibilityMetadata": {"assistantOnly": False, "isDiscoverable": True},
}

def make_action(identifier, mangled, title, summary, desc, param_title, keywords):
    a = json.loads(json.dumps(action))
    a["actionConfiguration"]["actionSummary"]["wrapper"]["summaryString"]["formatString"] = summary
    a["descriptionMetadata"] = {"descriptionText": s(desc), "searchKeywords": [s(k) for k in keywords]}
    a["fullyQualifiedTypeName"] = "Orgize." + identifier
    a["identifier"] = identifier
    a["mangledTypeName"] = a["mangledTypeNameV2"] = mangled
    a["title"] = s(title)
    a["parameters"][0]["title"] = s(param_title)
    return a

task_action = make_action(
    "AddTaskIntent", "6Orgize13AddTaskIntentV", "Aufgabe in Orgize anlegen", "${text} in Orgize anlegen",
    "Diktierte Aufgabe: Orgize nimmt Titel, Termin, Priorität, Personen, Projekt und Subtasks heraus und legt sie an.",
    "Aufgabe", ["orgize", "aufgabe", "task", "todo", "siri", "erinnern"])

quick_action = make_action(
    "QuickTaskIntent", "6Orgize15QuickTaskIntentV", "Aufgabe", "Aufgabe ${text}",
    "Aufgabe direkt eintippen: Termin, Wichtigkeit, Personen und Projekt werden herausgelesen.",
    "Aufgabe", ["org", "orgize", "aufgabe", "task", "todo"])

data = {
    "actions": {"AddToOrgizeIntent": action, "AddTaskIntent": task_action, "QuickTaskIntent": quick_action},
    "assistantEntities": [],
    "assistantIntentNegativePhrases": [],
    "assistantIntents": [],
    "autoShortcuts": [{
        "actionIdentifier": "QuickTaskIntent",
        "availabilityAnnotations": AVAIL,
        "phraseTemplates": [s("Aufgabe in ${applicationName}"), s("${applicationName} Aufgabe"), s("org ${applicationName}"),
                            s("Schnell Aufgabe in ${applicationName}")],
        "shortTitle": s("Aufgabe"),
        "systemImageName": "plus.circle",
    }, {
        "actionIdentifier": "AddTaskIntent",
        "availabilityAnnotations": AVAIL,
        "phraseTemplates": [s("Neue Aufgabe in ${applicationName}"), s("Aufgabe in ${applicationName} diktieren"),
                            s("${applicationName} Aufgabe hinzufügen"), s("Task in ${applicationName} hinzufügen")],
        "shortTitle": s("Aufgabe diktieren"),
        "systemImageName": "checklist",
    }, {
        "actionIdentifier": "AddToOrgizeIntent",
        "availabilityAnnotations": AVAIL,
        "phraseTemplates": [s("Zu ${applicationName} hinzufügen"), s("In ${applicationName} notieren")],
        "shortTitle": s("Zu Orgize hinzufügen"),
        "systemImageName": "tray.and.arrow.down",
    }],
    "entities": {},
    "enums": [],
    "generator": {"name": "xcode-tools", "version": "27A200c"},
    "negativePhrases": [],
    "queries": {},
    "shortcutTileColor": 5,
    "version": 1,
}

out = os.path.join(sys.argv[1], "Metadata.appintents")
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "extract.actionsdata"), "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
with open(os.path.join(out, "version.json"), "w") as f:
    json.dump({"toolsVersion": "27A200c", "version": "3.0"}, f, indent=2)
