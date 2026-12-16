#!/usr/bin/env python3
"""Writes Metadata.appintents for the Spotlight action "Zu Orgize hinzufügen".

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

data = {
    "actions": {"AddToOrgizeIntent": action},
    "assistantEntities": [],
    "assistantIntentNegativePhrases": [],
    "assistantIntents": [],
    "autoShortcuts": [{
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
