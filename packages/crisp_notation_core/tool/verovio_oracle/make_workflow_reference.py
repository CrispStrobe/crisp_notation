#!/usr/bin/env python3
"""Regenerate the small workflow oracle with verovio==6.3.0."""

import json
from pathlib import Path
from xml.etree import ElementTree

import verovio


def reference_for(source):
    toolkit = verovio.toolkit()
    toolkit.setOptions({"breaks": "encoded"})
    if not toolkit.loadFile(str(source)):
        raise ValueError(f"Could not load {source}")
    onsets = []
    for beat in toolkit.renderToTimemap():
        for note_id in beat.get("on", []):
            pitch = toolkit.getMIDIValuesForElement(note_id.split("-rend")[0])["pitch"]
            onsets.append([beat["qstamp"], beat["tstamp"], pitch])

    page_systems = []
    for page in range(1, toolkit.getPageCount() + 1):
        svg = ElementTree.fromstring(toolkit.renderToSVG(page))
        page_systems.append([
            sum(node.get("class") == "measure" for node in system.iter())
            for system in svg.iter()
            if system.get("class") == "system"
        ])
    return {"onsets": sorted(onsets), "pageSystems": page_systems}


def main():
    directory = Path(__file__).resolve().parents[2] / "test" / "data" / "reference"
    version = verovio.toolkit().getVersion()
    if version != "6.3.0-425dd7b":
        raise RuntimeError(f"Expected Verovio 6.3.0-425dd7b, got {version}")
    references = {
        source.stem: reference_for(source)
        for source in sorted(directory.glob("*.musicxml"))
    }
    output = {"verovio": version, "scores": references}
    (directory / "verovio.json").write_text(json.dumps(output, indent=2) + "\n")


if __name__ == "__main__":
    main()
