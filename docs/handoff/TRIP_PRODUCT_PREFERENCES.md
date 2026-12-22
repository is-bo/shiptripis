# Trip product preferences

Migration trips 0018 adds Journey.category_exceptions as a JSONField with default {}.

The journey API carries category_exceptions as a map from a globally unique active child key to true accept or false decline. The map overrides the refused_categories group default on create, on edit as a full replacement and in the journey detail. Validation accepts only active child keys and strict booleans and requires at least one selectable node to stay accepted, including the envelope root Documents with its optional Books child.

Matching and final acceptance judge every product line from its snapshot, child exception first and refused root otherwise. No check is relaxed and no per-product read is made. Rows without product snapshots follow their summary root.

The staff journey detail shows the saved exceptions with category labels.

The mobile journey form keeps every selectable node on by default. A group expands to toggle its children and, where the root is selectable, the root separately. Toggling the whole group clears its child exceptions. The review step and the journey detail show the effective refusals. English, French and Arabic strings are updated.

Migration trips 0018 is pending and must run if this deploys later.
