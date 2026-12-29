"""Puts the Markdown files of the repository root into the site, and makes their links work there."""

import os
import re

from mkdocs.structure.files import File

# File in the repository root -> page of the site.
ROOT_PAGES = {"README.md": "development.md", "CHANGELOG.md": "CHANGELOG.md", "cities/format.md": "city_format.md"}


def on_files(files, config):
    root = os.path.dirname(config.config_file_path)
    for source, page in ROOT_PAGES.items():
        files.append(File.generated(config, page, abs_src_path=os.path.join(root, source)))
    return files


def on_page_markdown(markdown, page, config, **kwargs):
    """The links are written for GitHub: from the root into docs/, and from docs/ to ../README.md.
    {{ app_url }} is APP_URL of app.properties: the pages never spell out the game's name."""
    if "{{ app_url }}" in markdown:
        props = os.path.join(os.path.dirname(config.config_file_path), "app.properties")
        with open(props, encoding="utf-8") as f:
            url = re.search(r"^APP_URL=(\S+)", f.read(), re.M).group(1)
        markdown = markdown.replace("{{ app_url }}", url)
    if page.file.src_uri in ROOT_PAGES.values():
        return markdown.replace("](cities/format.md", "](city_format.md").replace("](docs/", "](")
    markdown = markdown.replace("](../cities/format.md", "](city_format.md")
    return re.sub(r"\]\(\.\./README\.md(?=[#)])", "](development.md", markdown)
