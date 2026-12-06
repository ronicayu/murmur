#!/usr/bin/env python3
"""Add one release to the Sparkle feed, newest first.

usage: update-appcast.py FEED VERSION DMG EDSIGNATURE URL
Creates the feed when it does not exist. Refuses to change an item that is
already published with different bytes.
"""
import datetime
import email.utils
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
S = f"{{{SPARKLE}}}"

feed, version, dmg, signature, url = sys.argv[1:]
feed, dmg = pathlib.Path(feed), pathlib.Path(dmg)
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit(f"Only plain X.Y.Z versions go in the feed, got {version}")


def key(v):
    return tuple(int(p) for p in v.split("."))


if feed.exists():
    root = ET.fromstring(feed.read_bytes())
    channel = root.find("channel")
else:
    root = ET.Element("rss", {"version": "2.0"})
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "Murmur Updates"
    ET.SubElement(channel, "link").text = "https://github.com/ronicayu/murmur/releases"
    ET.SubElement(channel, "description").text = "Signed Murmur updates."
    ET.SubElement(channel, "language").text = "en"

items, prior_date = [], None
for item in channel.findall("item"):
    enclosure = item.find("enclosure")
    old = enclosure.get(f"{S}shortVersionString")
    if old == version:
        if enclosure.get(f"{S}edSignature") != signature or enclosure.get("length") != str(dmg.stat().st_size):
            raise SystemExit("Refusing to replace a published update with different bytes")
        prior_date = item.findtext("pubDate")
    else:
        items.append((key(old), item))
    channel.remove(item)

item = ET.Element("item")
ET.SubElement(item, "title").text = f"Murmur {version}"
ET.SubElement(item, "pubDate").text = prior_date or email.utils.format_datetime(
    datetime.datetime.now(datetime.timezone.utc))
ET.SubElement(item, f"{S}minimumSystemVersion").text = "14.0"
ET.SubElement(item, "enclosure", {
    "url": url, "length": str(dmg.stat().st_size), "type": "application/x-apple-diskimage",
    f"{S}version": version, f"{S}shortVersionString": version, f"{S}edSignature": signature})
items.append((key(version), item))
for _, it in sorted(items, key=lambda e: e[0], reverse=True)[:30]:
    channel.append(it)
ET.indent(root, space="  ")
feed.write_bytes(ET.tostring(root, encoding="utf-8", xml_declaration=True))
