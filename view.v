module main

import math
import strconv
import time
import ui

const ink = u32(0x25292e)
const muted = u32(0x59636e)
const border = u32(0xd1d9e0)
const subtle = u32(0xf6f8fa)
const green = u32(0x1a7f37)
const purple = u32(0x8250df)
const blue = u32(0x0969da)
const red = u32(0xcf222e)

fn with_github_url_menu(title ui.Element, issue Issue, repo Repository) ui.Element {
	target := issue.github_url(repo)
	mut menu := [ui.MenuEntry{ id: 'copy_github_url:${target}', title: 'Copy GitHub URL' }]
	if issue.kind == .prs {
		menu << ui.MenuEntry{ id: 'review_on_chatgpt:${target}', title: 'Review on ChatGPT.com' }
	}
	return ui.Element{
		...title
		menu: menu
	}
}

fn render_mode_switch(app &App, x f64) ui.Element {
	return ui.view('mode_switch', ui.rect(x, 12, 144, 30), bordered_box(0xe8ecf0, 6), [
		ui.button('mode_issues', 'Issues', ui.rect(1, 1, 78, 28),
			box(if app.kind == .issues { u32(0xffffff) } else { u32(0xe8ecf0) }, 5),
			ui.TextStyle{ size: 13, color: ink, bold: app.kind == .issues, align: .center }),
		ui.button('mode_prs', 'PRs', ui.rect(79, 1, 64, 28),
			box(if app.kind == .prs { u32(0xffffff) } else { u32(0xe8ecf0) }, 5),
			ui.TextStyle{ size: 13, color: ink, bold: app.kind == .prs, align: .center }),
	])
}

fn item_status_color(issue Issue) u32 {
	return if issue.kind == .prs && issue.state == 'MERGED' {
		purple
	} else if issue.kind == .prs && issue.state == 'CLOSED' {
		red
	} else if issue.state == 'OPEN' && !issue.is_draft {
		green
	} else if issue.kind == .issues && issue.state == 'CLOSED' && issue.state_reason != 'NOT_PLANNED' {
		purple
	} else {
		muted
	}
}

fn text_style(size f64, color u32, bold bool) ui.TextStyle {
	return ui.TextStyle{ size: size, color: color, bold: bold }
}

fn box(bg u32, radius f64) ui.BoxStyle {
	return ui.BoxStyle{ bg: bg, radius: radius }
}

fn bordered_box(bg u32, radius f64) ui.BoxStyle {
	return ui.BoxStyle{
		bg:            bg
		radius:        radius
		border_color:  border
		border_left:   1
		border_top:    1
		border_right:  1
		border_bottom: 1
	}
}

fn render_app(app &App, bounds ui.Rect) ui.Element {
	content := render_app_content(app, bounds)
	if !app.open_pr_visible { return content }
	mut children := content.children.clone()
	children << render_open_pr_dialog(app, bounds)
	return ui.Element{ ...content, children: children }
}

fn render_app_content(app &App, bounds ui.Rect) ui.Element {
	if app.active_issue > 0 && app.diff_visible { return render_pr_diff(app, bounds) }
	if app.active_issue > 0 { return render_detail(app, bounds) }
	w := bounds.width
	h := bounds.height
	margin := if w >= 800 { 18.0 } else { 12.0 }
	width := math.max(1, w - margin * 2)
	visible := app.visible_issues()
	items := if app.kind == .prs { 'pull requests' } else { 'issues' }
	mut children := []ui.Element{}
	children << render_mode_switch(app, margin)
	refresh := ui.button('refresh', if app.loading { '↻  Refreshing…' } else { '↻  Refresh' },
		ui.rect(margin + 156, 12, 132, 30), bordered_box(subtle, 6),
		ui.TextStyle{ size: 13, color: ink, align: .center })
	children << ui.Element{
		...refresh
		enabled:             !app.loading
		tooltip:             'Refresh ${items} (⌘R / Ctrl+R / F5)'
		accessibility_label: 'Refresh ${items}'
	}
	children << ui.view('toolbar_separator', ui.rect(margin + 306, 16, 1, 22), box(border, 0), [])
	children << ui.label('repository', app.repo.str(), ui.rect(margin + 326, 12, math.max(1, width - 326 - 182 - 196), 30),
		text_style(17, ink, true))
	children << ui.label('ci_counts', app.ci_counts_label(), ui.rect(w - margin - 170 - 196, 12, 188, 30),
		ui.TextStyle{ size: 12, color: muted, align: .right })
	stop_ci := ui.button('stop_all_ci', if app.stop_ci_loading { 'Stopping CI…' } else { '■  Stop all CI' },
		ui.rect(w - margin - 170, 10, 170, 34), ui.BoxStyle{ bg: red, radius: 6 },
		ui.TextStyle{ size: 14, color: 0xffffff, bold: true, align: .center })
	children << ui.Element{
		...stop_ci
		enabled:             app.can_stop_ci()
		tooltip:             'Cancel every running or queued GitHub Actions run in ${app.repo}'
		accessibility_label: 'Stop all CI jobs'
	}
	filtered := app.search_text() != '' || app.author != 'Author' || app.label != 'Labels'
		|| app.assignee != 'Assignees' || app.milestone != 'Milestones'
	search_width := math.max(1, width - if filtered { 130.0 } else { 0.0 })
	search := ui.text_field_with_change('search',
		'Filter loaded ${items} by title, #number or author…', app.search_text(),
		ui.rect(margin, 54, search_width, 32), bordered_box(0xffffff, 6),
		text_style(13, ink, false), 0)
	children << ui.Element{
		...search
		autocorrect:         false
		tooltip:             'Filter loaded ${items} locally after a 100 ms typing pause. Load more to include older ${items}. ⌘F / Ctrl+F'
		accessibility_label: 'Filter loaded ${items}'
	}
	if filtered {
		children << ui.button('clear_filters', 'Clear filters', ui.rect(w - margin - 120, 54, 120, 32),
			bordered_box(subtle, 6), text_style(12, muted, false))
	}
	mut top := 100.0
	if app.chatgpt_review_error != '' {
		notice := error_notice('chatgpt_review_error', app.chatgpt_review_error, width, top)
		children << ui.Element{ ...notice, frame: ui.rect(margin, top, width, notice.frame.height) }
		top += notice.frame.height + 14
	}
	if app.error != '' {
		children << ui.view('error_banner', ui.rect(margin, top, width, 90),
			ui.BoxStyle{ bg: 0xffebe9, radius: 7, border_color: 0xff8182, border_left: 3 }, [
				ui.label('error_heading', 'Could not load ${items}. Refresh to try again.',
					ui.rect(16, 10, math.max(1, width - 32), 22), text_style(14, 0x82071e, true)),
				ui.label('error_detail', app.error, ui.rect(16, 36, math.max(1, width - 32), 44),
					ui.TextStyle{ size: 12, color: 0x82071e, lines: 2, valign: .top }),
			])
		top += 106
	}
	header_height := if width >= 1180 { 48.0 } else { 86.0 }
	list_height := math.max(header_height + 60, h - top - 44)
	children << ui.view('issue_list', ui.rect(margin, top, width, list_height),
		bordered_box(0xffffff, 8), [
			render_header(app, width, header_height, visible),
			render_issues(app, visible, width, list_height - header_height - 2, header_height),
		])
	mut status := if app.error != '' {
		if app.issues.len > 0 {
			'Refresh failed · ${app.issues.len} previously loaded ${items} retained'
		} else {
			'Could not load ${items}'
		}
	} else if app.loading {
		if app.issues.len == 0 {
			'Loading ${items} from GitHub…'
		} else if app.list_received {
			'${visible.len} shown · loading more ${items}…'
		} else if app.list_cached {
			'${visible.len} stored ${items} shown · refreshing…'
		} else {
			'Refreshing ${items}…'
		}
	} else if app.loaded_state == '' {
		'Waiting for GitHub'
	} else {
		total := if app.state == 'OPEN' { app.open_count } else { app.closed_count }
		'${visible.len} shown · ${app.issues.len} of ${format_count(total)} ${app.state.to_lower()} loaded'
	}
	if app.selected.len > 0 { status += ' · ${app.selected.len} selected' }
	if app.stop_ci_loading {
		status += ' · Stopping CI runs…'
	} else if app.stop_ci_message != '' {
		status += ' · ${app.stop_ci_message}'
	}
	if app.storage_error != '' { status += ' · Could not save ${items} locally' }
	children << ui.with_tooltip(ui.label('status', status, ui.rect(margin, top + list_height + 6, math.max(1, width - 320), 22),
		text_style(11, muted, false)), app.storage_error)
	if app.has_next {
		load_more := ui.button('load_more', if app.loading {
			'Loading…'
		} else {
			'Load more ${app.kind.label().to_lower()}'
		},
			ui.rect(w - margin - 152, top + list_height + 6, 152, 28), bordered_box(subtle, 6),
			text_style(12, ink, false))
		children << ui.Element{ ...load_more, enabled: !app.loading }
	} else if app.updated != '' && !app.loading {
		children << ui.label('updated', 'Updated at ${app.updated}',
			ui.rect(w - margin - 180, top + list_height + 6, 180, 22),
			ui.TextStyle{ size: 11, color: muted, align: .right })
	}
	return ui.screen(0xffffff, children)
}

fn render_header(app &App, width f64, height f64, visible []Issue) ui.Element {
	mut children := [
		ui.checkbox('select_all', '', app.all_visible_selected(visible), ui.rect(12, 12, 22, 24),
			text_style(12, muted, false)),
		ui.button('open', 'Open', ui.rect(40, 9, 64, 30), box(subtle, 0),
			text_style(14, if app.state == 'OPEN' { ink } else { muted }, app.state == 'OPEN')),
		ui.with_action(ui.button('open_count', if app.loaded_state == '' {
			'…'
		} else {
			format_count(app.open_count)
		},
			ui.rect(100, 14, 48, 20), box(0xe8ecf0, 10), text_style(12, ink, true)), 'open'),
		ui.button('closed', 'Closed', ui.rect(164, 9, 74, 30), box(subtle, 0),
			text_style(14, if app.state == 'CLOSED' { ink } else { muted }, app.state == 'CLOSED')),
		ui.with_action(ui.button('closed_count', if app.loaded_state == '' {
			'…'
		} else {
			format_count(app.closed_count)
		},
			ui.rect(234, 14, 72, 20), box(0xe8ecf0, 10), text_style(12, ink, true)), 'closed'),
	]
	if width > 430 {
		children << ui.view('density', ui.rect(width - 94, 8, 76, 32), bordered_box(0xe8ecf0, 6), [
			ui.with_tooltip(ui.button('comfortable', '▤', ui.rect(1, 1, 37, 30),
				box(if app.compact { u32(0xe8ecf0) } else { u32(0xffffff) }, 5),
				text_style(21, muted, false)), 'Comfortable rows'),
			ui.with_tooltip(ui.button('compact', '☰', ui.rect(38, 1, 37, 30),
				box(if app.compact { u32(0xffffff) } else { u32(0xe8ecf0) }, 5),
				text_style(18, muted, false)), 'Compact rows'),
		])
	}
	names := ['Author', 'Labels', 'Milestones', 'Assignees']
	ids := ['author', 'label', 'milestone', 'assignee']
	values := [app.author, app.label, app.milestone, app.assignee]
	wide := width >= 1180
	controls_width := if wide { 728.0 } else { width - 36 }
	sort_width := math.min(224, controls_width * 0.36)
	filter_width := (controls_width - sort_width) / 4 - 2
	start := if wide { width - 854 } else { 18.0 }
	y := if wide { 9.0 } else { 48.0 }
	for i, name in names {
		children << ui.with_tooltip(ui.dropdown(ids[i], values[i], app.filter_options(name),
			ui.rect(start + i * (filter_width + 2), y, filter_width, 28),
			box(subtle, 5), text_style(12, muted, false)),
			'Filter the loaded ${app.kind.label()} by ${name.to_lower()}')
	}
	sort_x := start + 4 * (filter_width + 2)
	children << ui.label('sort_label', 'Sort:', ui.rect(sort_x, y, 34, 28),
		text_style(12, muted, false))
	sort_menu := ui.dropdown('sort', app.sort, issue_sort_options,
		ui.rect(sort_x + 34, y, sort_width - 34, 28), box(subtle, 5), text_style(12, muted, false))
	children << ui.Element{
		...sort_menu
		tooltip: 'Sort loaded ${app.kind.label()} by creation date, latest activity (Recently updated), or comment count. Load more to include older ${app.kind.label()}.'
		accessibility_label: 'Sort ${app.kind.label()}'
	}
	return ui.view('list_header', ui.rect(1, 1, width - 2, height - 1),
		ui.BoxStyle{ bg: subtle, border_color: border, border_bottom: 1 }, children)
}

fn render_issues(app &App, visible []Issue, width f64, height f64, top f64) ui.Element {
	items := if app.kind == .prs { 'pull requests' } else { 'issues' }
	mut rows := []ui.Element{}
	if visible.len == 0 && app.loading && app.issues.len == 0 {
		for i in 0 .. 10 {
			rows << ui.view('skeleton_${i}', ui.rect(0, i * 52, width - 2, 52),
				ui.BoxStyle{ bg: 0xffffff, border_color: border, border_bottom: 1 }, [
					ui.view('skeleton_icon_${i}', ui.rect(40, 10, 18, 18), box(0xeaeef2, 9), []),
					ui.view('skeleton_title_${i}', ui.rect(64, 10, math.max(1, width * (0.65 - i % 3 * 0.09)), 14),
						box(0xeaeef2, 4), []),
					ui.view('skeleton_meta_${i}', ui.rect(64, 32, math.max(1, width * 0.28), 10), box(subtle, 3), []),
				])
		}
	} else if visible.len == 0 {
		title := if app.error != '' {
			'${app.kind.label()} could not be loaded'
		} else if app.issues.len > 0 {
			'No ${items} match your filters'
		} else {
			'No ${app.state.to_lower()} ${items}'
		}
		message := if app.error != '' {
			'Check the message above and use Refresh to try again.'
		} else if app.issues.len > 0 {
			'Try another search or clear the filters.'
		} else {
			'You’re all caught up.'
		}
		rows << ui.label('empty_title', title, ui.rect(24, 72, math.max(1, width - 48), 32),
			ui.TextStyle{ size: 20, bold: true, color: ink, align: .center })
		rows << ui.label('empty_description', message, ui.rect(24, 114, math.max(1, width - 48), 28),
			ui.TextStyle{ size: 14, color: muted, align: .center })
	} else {
		mut y := 0.0
		now := time.now()
		for issue in visible {
			row := render_issue(app, issue, width - 2, y, now)
			y += row.frame.height
			rows << row
		}
	}
	return ui.scroll(app.list_scroll_id(), ui.rect(1, top, width - 2, height), 0xffffff, rows)
}

// This estimate only chooses row height and where badges fit. ui performs
// the actual text layout; titles are kept intact and available as tooltips.
fn estimated_text_width(text string, size f64) f64 {
	mut width := 0.0
	for ch in text.runes() {
		width += size * if ch in [`i`, `l`, `I`, `!`, `.`, `,`, `:`, `;`, ` `, `'`] {
			0.3
		} else if ch in [`m`, `w`, `M`, `W`, `@`] {
			0.86
		} else if ch > 127 {
			0.85
		} else {
			0.56
		}
	}
	return width
}

fn render_issue(app &App, issue Issue, width f64, y f64, now time.Time) ui.Element {
	id := 'issue_${issue.number}'
	selected := app.selected[issue.number] or { false }
	bg := if selected { u32(0xf0f7ff) } else { u32(0xffffff) }
	font := if app.compact { 13.0 } else { 14.0 }
	padding := if app.compact { 5.0 } else { 8.0 }
	available := math.max(60, width - 160)
	title_width := estimated_text_width(issue.title, font)
	lines := if title_width > available { 2 } else { 1 }
	title_height := lines * (font + 3)
	mut badge_width := 0.0
	for label in issue.labels.nodes { badge_width += estimated_text_width(label.name, 12) + 33 }
	inline_badges := title_width + badge_width + 16 < available
	badge_line := issue.labels.nodes.len > 0 && !inline_badges && !app.compact
	heading_height := if inline_badges && issue.labels.nodes.len > 0 { math.max(title_height, 22) } else { title_height }
	meta_y := padding + heading_height + 3 + if badge_line { 27.0 } else { 0.0 }
		+ if issue.has_merge_conflicts() { 22.0 } else { 0.0 }
	additions := '+${issue.additions}'
	deletions := '−${issue.deletions}'
	// Reserve room for bold digits and native label insets so counts stay complete.
	additions_width := additions.len * 8.4 + 8
	deletions_width := deletions.runes().len * 8.4 + 8
	diff_width := additions_width + 6 + deletions_width
	meta_width := width - 160 - if issue.kind == .prs { diff_width + 12 } else { 0.0 }
	meta_text := '#${issue.number}${if issue.kind == .prs && (issue.is_draft || issue.state == 'MERGED') {
		' · ${issue.status()}'
	} else {
		''
	}} · ${if issue.author.login == '' { 'ghost' } else { issue.author.login }} opened ${relative_time(issue.created_at, now)}${if issue.kind == .prs && issue.state == 'MERGED' && issue.merged_at != '' {
		' · merged ${relative_time(issue.merged_at, now)}'
	} else {
		''
	}}${if issue.codex_review_passed() && issue.state != 'OPEN' { ' · review passed' } else { '' }}${app.chatgpt_review_marker(issue)}'
	// Allow the additional merge timestamp to wrap on narrow windows.
	meta_lines := if issue.kind == .prs && issue.state == 'MERGED' && issue.merged_at != ''
		&& estimated_text_width(meta_text, 11) > meta_width {
		int(math.min(6, math.max(2, math.ceil(estimated_text_width(meta_text, 11) / (math.max(1, meta_width) * 0.8)))))
	} else {
		1
	}
	meta_height := meta_lines * 16
	row_height := meta_y + meta_height + padding
	mut children := [
		ui.checkbox('select_${issue.number}', '', selected, ui.rect(12, padding, 22, 24),
			text_style(12, muted, false)),
		item_icon('${id}_status', issue, ui.rect(40, padding, 18, 18), bg),
		with_github_url_menu(ui.with_tooltip(ui.label('${id}_title', issue.title,
			ui.rect(64, padding, available, title_height),
			ui.TextStyle{ size: font, color: ink, bold: true, lines: lines, valign: .top }), issue.title), issue, app.repo),
		ui.label('${id}_meta', meta_text,
			ui.rect(64, meta_y, math.max(1, meta_width), meta_height),
			ui.TextStyle{ size: 11, color: muted, lines: meta_lines, valign: .top }),
	]
	if issue.has_merge_conflicts() {
		children << ui.with_tooltip(ui.view('${id}_conflicts', ui.rect(64, meta_y - 22, 76, 18),
			box(0xffebe9, 9), [
				ui.label('${id}_conflicts_text', 'Conflicts', ui.rect(6, 0, 64, 18),
					ui.TextStyle{ size: 11, color: red, bold: true, align: .center }),
			]), 'Resolve merge conflicts before squash merging.')
	}
	if issue.kind == .prs && issue.state == 'OPEN' && issue.codex_review_passed() {
		label_x := 64 + estimated_text_width(meta_text, 11) + 8
		children << ui.label('${id}_review_passed', '✓ review passed', ui.rect(label_x, meta_y, 96, 16),
			ui.TextStyle{ size: 11, color: green, bold: true, valign: .top })
		if app.list_merge_ready(issue) && label_x + 96 + 118 < width - 96 - diff_width {
			merging := app.merging_pr(issue.number)
			failure := app.merge_errors[issue.number] or { '' }
			button := ui.button('list_squash_merge_${issue.number}', if merging { 'Merging…' } else if failure != '' { 'Retry merge' } else { 'Squash & merge' },
				ui.rect(label_x + 102, meta_y - 3, 118, 22), box(green, 6), text_style(11, 0xffffff, true))
			children << ui.Element{ ...button, enabled: !app.merge_loading && !app.ready_loading && !app.close_pr_loading,
				tooltip: if failure != '' { 'Squash merge failed: ${failure}' } else { 'Squash this pull request into its base branch.' },
				accessibility_label: 'Squash merge pull request #${issue.number}' }
		}
	}
	if issue.kind == .prs {
		children << ui.with_tooltip(ui.view('${id}_diff', ui.rect(width - 96 - diff_width, meta_y, diff_width, 16),
			ui.BoxStyle{ transparent: true }, [
				ui.label('${id}_additions', additions, ui.rect(0, 0, additions_width, 16),
					text_style(12, green, true)),
				ui.label('${id}_deletions', deletions, ui.rect(additions_width + 6, 0, deletions_width, 16),
					text_style(12, red, true)),
			]), '${issue.additions} lines added, ${issue.deletions} lines removed')
	}
	if selected {
		children << ui.view('${id}_selected', ui.rect(0, 0, 3, row_height), box(blue, 0), [])
	}
	if issue.labels.nodes.len > 0 && (inline_badges || badge_line) {
		mut x := if inline_badges { 64 + title_width + 12 } else { 64.0 }
		badge_y := if inline_badges { padding } else { padding + title_height + 5 }
		for i, label in issue.labels.nodes {
			label_width := estimated_text_width(label.name, 12) + 26
			if x + label_width > width - 106 {
				children << ui.with_tooltip(ui.label('${id}_extra_labels', '+${issue.labels.nodes.len - i}',
					ui.rect(x, badge_y, 40, 22), text_style(12, muted, false)),
					issue.labels.nodes[i..].map(it.name).join(', '))
				break
			}
			color := strconv.parse_uint(label.color, 16, 32) or { u64(0x59636e) }
			children << ui.view('${id}_label_${i}', ui.rect(x, badge_y, label_width, 22), box(u32(color), 11), [
				ui.label('${id}_label_text_${i}', label.name, ui.rect(6, 0, label_width - 12, 22),
					ui.TextStyle{ size: 12, bold: true, color: contrasting_text(u32(color)), align: .center }),
			])
			x += label_width + 6
		}
	}
	if issue.comments.total > 0 {
		children << ui.with_tooltip(ui.view('${id}_comments', ui.rect(width - 78, row_height / 2 - 11, 60, 22),
			ui.BoxStyle{ transparent: true }, [
				ui.view('${id}_comment_icon', ui.rect(0, 2, 15, 13),
					ui.BoxStyle{
						bg:            bg
						radius:        2
						border_color:  muted
						border_left:   1.5
						border_top:    1.5
						border_right:  1.5
						border_bottom: 1.5
					}, []),
				ui.label('${id}_comment_count', '${issue.comments.total}', ui.rect(22, 0, 38, 22),
					text_style(13, muted, false)),
			]), '${issue.comments.total} comments')
	}
	return ui.Element{
		...ui.clickable_view(id, ui.rect(0, y, width, row_height),
			ui.BoxStyle{ bg: bg, border_color: border, border_bottom: 1 }, children)
		key:                 id
		cursor:              'pointer'
		accessibility_label: '${issue.kind.singular()} #${issue.number}: ${issue.title}. Open description and comments.'
	}
}

fn item_icon(id string, issue Issue, frame ui.Rect, bg u32) ui.Element {
	if issue.kind == .issues { return issue_icon(id, issue.state, issue.state_reason, frame, bg) }
	color := item_status_color(issue)
	mut children := [
		ui.view('${id}_left', ui.rect(3, 4, 2, 10), box(color, 0), []),
		ui.view('${id}_branch', ui.rect(10, 4, 5, 2), box(color, 0), []),
		ui.view('${id}_right', ui.rect(13, 4, 2, 10), box(color, 0), []),
	]
	for i, pos in [ui.rect(1, 0, 6, 6), ui.rect(1, 12, 6, 6), ui.rect(11, 12, 6, 6)] {
		children << ui.view('${id}_node_${i}', pos, box(color, 3), [
			ui.view('${id}_node_inner_${i}', ui.rect(1.5, 1.5, 3, 3), box(bg, 1.5), []),
		])
	}
	return ui.with_tooltip(ui.view(id, frame, ui.BoxStyle{ transparent: true }, children), issue.status())
}

fn issue_icon(id string, state string, reason string, frame ui.Rect, bg u32) ui.Element {
	color := if state == 'OPEN' {
		green
	} else if reason == 'NOT_PLANNED' {
		muted
	} else {
		purple
	}
	return ui.view(id, frame, box(color, 9), [
		ui.view('${id}_inside', ui.rect(2, 2, 14, 14), box(bg, 7), [
			if state == 'OPEN' {
				ui.view('${id}_dot', ui.rect(5, 5, 4, 4), box(color, 2), [])
			} else {
				ui.label('${id}_check', if reason == 'NOT_PLANNED' { '−' } else { '✓' },
					ui.rect(0, -1, 14, 15), ui.TextStyle{ size: 12, color: color, bold: true, align: .center })
			},
		]),
	])
}

fn contrasting_text(color u32) u32 {
	r := f64((color >> 16) & 255)
	g := f64((color >> 8) & 255)
	b := f64(color & 255)
	return if r * 0.299 + g * 0.587 + b * 0.114 > 150 { u32(0x25292e) } else { u32(0xffffff) }
}
