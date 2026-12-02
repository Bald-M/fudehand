# Diagram Templates Design

Issue #268. Depends on #264 (connectors), #265 (shapes), and #266 (entity tables).

## Intent

The launch window's templates are all interface designs. People who want a mind map, flowchart, or ER diagram should be able to
start from one, find it by searching, and have Agents do the same.

## Goals

- Five bundled templates: Mind Map, Concept Map, Basic Flowchart, Sequence Flow, E-commerce ER Model, built from connectors,
  shapes, and entity tables. Mind Map branches are thick curves without arrowheads, one color per branch, and follow their cards.
- A search field beside the launch window's Templates heading. It matches a template's name, description, and keywords in all
  four languages at once, so "思维导图" works in an English UI.
- Descriptions and keywords are localized like names; the description is the card's tooltip.
- `app_list_templates` takes an optional `query` with the same rules and returns `description`.

## Non-goals

Mind-map editing behavior, kanban templates, AI-generated mind maps, template thumbnails or categories.

## Constraints

- Each-branch-a-color conflicts with the single accent in the design foundations: they gain branch colors, for diagrams only.
- Diagram templates are exempt from the "Design system" frame and the text-inside-auto-layout rule; the other foundation checks stay.

## Approaches

1. Author the templates in the running App with the Fudehand tools and save them (picked): the files are what the App writes.
2. Generate them with a script: a build step to maintain for static files.
3. Hand-write the JSON: error-prone.

## Left to the builder

Diagram content and copy (English, real-sounding), the branch hues, and layout.
