# InsightFlow — Design System

## Direction

InsightFlow uses a dark, technical, calm visual language: high legibility, restrained contrast, glass-like surfaces, and ambient color fields that support long analysis sessions without competing with data.

## Color principles

- Backgrounds: deep navy and charcoal surfaces.
- Text: strong primary text with muted secondary text.
- Accent: restrained electric blue for interactive focus and analysis actions.
- Status: distinct green, amber, and red states with text/icon support—not color alone.
- Avoid decorative colors that imply data meaning without a legend.

## Typography

- Use the Flutter Material typography system as the baseline.
- Prefer clear hierarchy: page title, section title, body, helper text, and metadata.
- Keep analytical values and table headers visually scannable.
- Do not use all-caps for long labels or critical instructions.

## Layout

- Desktop: navigation plus focused work area with bounded content widths.
- Narrow panes and Excel task panes: prevent horizontal overflow; wrap or collapse secondary content.
- Use consistent spacing, alignment, and reusable glass/surface components.
- Tables and charts must remain readable at the smallest supported viewport.

## Interaction

- Every destructive or consequential action needs a clear confirmation or reversible path.
- Show loading, empty, success, and error states explicitly.
- Respect reduced-motion preferences.
- Keep focus, keyboard navigation, and readable contrast intact.

## Product-specific guidance

Data visualizations must explain scope, units, filters, and uncertainty. Suggested schema relationships are candidates, not authoritative facts.
