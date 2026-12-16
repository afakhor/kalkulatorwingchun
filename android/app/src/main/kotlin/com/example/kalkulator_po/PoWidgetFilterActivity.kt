package com.example.kalkulator_po

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.Editable
import android.text.Spannable
import android.text.SpannableString
import android.text.TextWatcher
import android.text.style.BackgroundColorSpan
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.util.Calendar

/// FILTER WIDGET ARSIP PO — popup kalender + search customer.
///
/// Homescreen widget (RemoteViews) tidak bisa menampung kolom ketik
/// atau kalender interaktif. Karena itu tap Tanggal/Customer di
/// widget membuka Activity kecil ini:
/// - Tanggal: kalender saja. Tap 1x = awal, tap 2x tanggal yang sama
///   = tanggal tertentu dipilih, tap tanggal lain = range.
/// - Customer: kolom ketik dengan ghost auto-complete + suggestion
///   folder customer. Kosong/Semua customer = customer null.
/// Sesudah memilih, filter disimpan lalu widget digambar ulang dan
/// omset di kanan langsung mengikuti tanggal/customer terpilih.
class PoWidgetFilterActivity : Activity() {

    companion object {
        const val EXTRA_MODE = "mode_filter"
        const val MODE_DATE = "date"
        const val MODE_CUSTOMER = "customer"
    }

    private val accent = Color.rgb(37, 99, 235)
    private val accentSoft = Color.rgb(219, 234, 254)
    private val muted = Color.rgb(102, 102, 102)
    private val border = Color.rgb(209, 213, 219)
    private val surfaceSoft = Color.rgb(243, 244, 246)

    private lateinit var rows: List<JSONObject>
    private lateinit var state: PoWidgetFilter.State

    // Kalender
    private var pendingDate: String? = null
    private var shownYear: Int = 2026
    private var shownMonth: Int = 1
    private var calendarBox: LinearLayout? = null
    private var omsetText: TextView? = null

    // Search customer
    private var searchInput: EditText? = null
    private var ghostText: TextView? = null
    private var suggestionBox: LinearLayout? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        rows = PoWidgetFilter.readRows(this)
        state = PoWidgetFilter.read(this)
        setFinishOnTouchOutside(true)

        val mode = intent.getStringExtra(EXTRA_MODE)
        if (mode == MODE_CUSTOMER) buildCustomer() else buildCalendar()
        window.setLayout(
            (resources.displayMetrics.widthPixels * 0.94).toInt(),
            ViewGroup.LayoutParams.WRAP_CONTENT
        )
    }

    // -----------------------------------------------------------------
    // Kalender
    // -----------------------------------------------------------------

    private fun buildCalendar() {
        val start = state.range().first ?: PoWidgetFilter.todayIso()
        shownYear = start.substring(0, 4).toIntOrNull() ?: 2026
        shownMonth = start.substring(5, 7).toIntOrNull() ?: 1

        val root = verticalRoot()
        root.addView(header("Kalender", showAllDates = true))

        omsetText = TextView(this).apply {
            textSize = 15f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(accent)
            setPadding(0, dp(2), 0, dp(8))
        }
        root.addView(omsetText)

        calendarBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        root.addView(calendarBox)

        val hint = TextView(this).apply {
            text = "Tap 1x = mulai. Tap 2x tanggal yang sama = tanggal itu dipilih. " +
                "Tap tanggal lain = range."
            textSize = 11f
            setTextColor(muted)
            gravity = Gravity.CENTER
            setPadding(dp(8), dp(10), dp(8), 0)
        }
        root.addView(hint)

        setContentView(root)
        drawCalendar()
    }

    private fun drawCalendar() {
        val box = calendarBox ?: return
        box.removeAllViews()
        updateOmsetPreview()

        val nav = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        nav.addView(iconButton("‹") { shiftMonth(-1) })
        nav.addView(TextView(this).apply {
            text = "${monthName(shownMonth)} $shownYear"
            textSize = 16f
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        nav.addView(iconButton("›") { shiftMonth(1) })
        box.addView(nav)

        val week = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        listOf("Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min").forEach { day ->
            week.addView(TextView(this).apply {
                text = day
                textSize = 10f
                setTypeface(typeface, Typeface.BOLD)
                setTextColor(muted)
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                setPadding(0, dp(6), 0, dp(4))
            })
        }
        box.addView(week)

        val calendar = Calendar.getInstance().apply {
            clear()
            set(shownYear, shownMonth - 1, 1)
        }
        // Calendar: Minggu=1 .. Sabtu=7. Ubah jadi Senin=0 .. Minggu=6.
        val lead = (calendar.get(Calendar.DAY_OF_WEEK) + 5) % 7
        val dayCount = calendar.getActualMaximum(Calendar.DAY_OF_MONTH)
        val datesWithPo = PoWidgetFilter.datesWithPo(rows, state.customer)
        val today = PoWidgetFilter.todayIso()
        val (rangeStart, rangeEnd) = if (pendingDate != null) {
            pendingDate to pendingDate
        } else {
            state.range()
        }

        var day = 1
        while (day <= dayCount) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
            }
            for (column in 0..6) {
                if ((day == 1 && column < lead) || day > dayCount) {
                    row.addView(View(this).apply {
                        layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f)
                    })
                } else {
                    val iso = PoWidgetFilter.iso(shownYear, shownMonth, day)
                    row.addView(dayButton(
                        day = day,
                        iso = iso,
                        endpoint = rangeStart != null && (iso == rangeStart || iso == rangeEnd),
                        inRange = rangeStart != null && rangeEnd != null &&
                            iso > rangeStart && iso < rangeEnd,
                        pending = iso == pendingDate,
                        today = iso == today,
                        hasPo = datesWithPo.contains(iso)
                    ))
                    day++
                }
            }
            box.addView(row)
        }
    }

    private fun dayButton(
        day: Int,
        iso: String,
        endpoint: Boolean,
        inRange: Boolean,
        pending: Boolean,
        today: Boolean,
        hasPo: Boolean
    ): Button {
        return Button(this).apply {
            text = if (hasPo) "$day\n•" else day.toString()
            textSize = 13f
            setPadding(0, 0, 0, 0)
            minWidth = 0
            minHeight = 0
            minimumWidth = 0
            minimumHeight = 0
            isAllCaps = false
            setTextColor(if (endpoint) Color.WHITE else Color.BLACK)
            if (endpoint || pending) setTypeface(typeface, Typeface.BOLD)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(
                    when {
                        endpoint -> accent
                        inRange -> accentSoft
                        pending -> accentSoft
                        else -> Color.TRANSPARENT
                    }
                )
                if (pending || today) {
                    setStroke(dp(if (pending) 2 else 1), accent)
                }
            }
            layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f).apply {
                setMargins(dp(1), dp(1), dp(1), dp(1))
            }
            setOnClickListener { tapDate(iso) }
        }
    }

    private fun tapDate(iso: String) {
        val pending = pendingDate
        when {
            pending == null -> {
                // Tap pertama: tandai awal. Omset langsung mem-preview
                // tanggal ini, tetapi pilihan belum disimpan.
                pendingDate = iso
                drawCalendar()
            }
            pending == iso -> {
                // Tap kedua pada tanggal yang sama: tanggal tertentu.
                saveAndFinish(
                    state.copy(
                        mode = PoWidgetFilter.MODE_SINGLE,
                        start = iso,
                        end = iso
                    )
                )
            }
            else -> {
                // Tap tanggal lain: range dari tap pertama ke tap kedua.
                val start = minOf(pending, iso)
                val end = maxOf(pending, iso)
                saveAndFinish(
                    state.copy(
                        mode = PoWidgetFilter.MODE_RANGE,
                        start = start,
                        end = end
                    )
                )
            }
        }
    }

    private fun shiftMonth(delta: Int) {
        val calendar = Calendar.getInstance().apply {
            clear()
            set(shownYear, shownMonth - 1, 1)
            add(Calendar.MONTH, delta)
        }
        shownYear = calendar.get(Calendar.YEAR)
        shownMonth = calendar.get(Calendar.MONTH) + 1
        drawCalendar()
    }

    private fun updateOmsetPreview() {
        val previewState = if (pendingDate != null) {
            state.copy(
                mode = PoWidgetFilter.MODE_SINGLE,
                start = pendingDate,
                end = pendingDate
            )
        } else {
            state
        }
        val total = PoWidgetFilter.omset(rows, previewState)
        val customerPart = state.customer?.let { " • $it" } ?: ""
        omsetText?.text =
            "Omset$customerPart Rp ${PoWidgetFilter.formatRibuan(total)}"
    }

    // -----------------------------------------------------------------
    // Search folder customer: ketik + ghost auto-complete + suggestion
    // -----------------------------------------------------------------

    private fun buildCustomer() {
        val root = verticalRoot()
        root.addView(header("Folder customer", showAllDates = false))

        val searchFrame = FrameLayout(this).apply {
            background = rounded(Color.WHITE, border, 11)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }

        ghostText = TextView(this).apply {
            textSize = 16f
            setTextColor(muted)
            setPadding(dp(12), dp(11), dp(12), dp(11))
            maxLines = 1
        }
        searchFrame.addView(
            ghostText,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )

        searchInput = EditText(this).apply {
            hint = "Ketik nama customer…"
            textSize = 16f
            setTextColor(Color.BLACK)
            setHintTextColor(muted)
            setPadding(dp(12), dp(11), dp(12), dp(11))
            background = null
            maxLines = 1
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_SEARCH ||
                    actionId == EditorInfo.IME_ACTION_DONE
                ) {
                    chooseFirstSuggestion()
                    true
                } else {
                    false
                }
            }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(
                    s: CharSequence?, start: Int, count: Int, after: Int
                ) = Unit

                override fun onTextChanged(
                    s: CharSequence?, start: Int, before: Int, count: Int
                ) = Unit

                override fun afterTextChanged(s: Editable?) {
                    updateGhost()
                    drawSuggestions()
                }
            })
        }
        searchFrame.addView(
            searchInput,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        )
        root.addView(searchFrame)

        suggestionBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(8), 0, 0)
        }
        val scroll = ScrollView(this).apply {
            addView(suggestionBox)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(330)
            )
        }
        root.addView(scroll)

        setContentView(root)
        updateGhost()
        drawSuggestions()

        searchInput?.post {
            searchInput?.requestFocus()
            val imm = getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager
            imm.showSoftInput(searchInput, InputMethodManager.SHOW_IMPLICIT)
        }
    }

    private fun completionFor(query: String): String? {
        val needle = query.trim().lowercase()
        if (needle.isEmpty()) return null
        return PoWidgetFilter.customerNames(rows).firstOrNull {
            it.lowercase().startsWith(needle) && it.lowercase() != needle
        }
    }

    private fun updateGhost() {
        val input = searchInput ?: return
        val ghost = ghostText ?: return
        val query = input.text.toString()
        val completion = completionFor(query)
        ghost.text = if (completion == null) {
            ""
        } else {
            // Bagian yang sudah diketik dibuat transparan di lapisan
            // ghost; yang terlihat hanya sisa auto-complete-nya.
            val text = SpannableString(query + completion.substring(query.length))
            text.setSpan(
                android.text.style.ForegroundColorSpan(Color.TRANSPARENT),
                0,
                query.length,
                Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
            )
            text
        }
    }

    private fun drawSuggestions() {
        val box = suggestionBox ?: return
        val query = searchInput?.text?.toString().orEmpty()
        val needle = query.trim().lowercase()
        box.removeAllViews()

        completionFor(query)?.let { completion ->
            box.addView(suggestionRow(
                title = "Auto complete: $completion",
                total = null,
                query = query,
                dashed = true
            ) {
                searchInput?.setText(completion)
                searchInput?.setSelection(completion.length)
            })
        }

        if (needle.isEmpty()) {
            box.addView(suggestionRow(
                title = "Semua customer",
                total = PoWidgetFilter.customerOmset(rows, state, null),
                query = query,
                selected = state.customer == null
            ) {
                saveAndFinish(state.copy(customer = null))
            })
        }

        val names = PoWidgetFilter.customerNames(rows)
            .filter { needle.isEmpty() || it.lowercase().contains(needle) }
            .sortedWith(
                compareBy<String> { if (it.lowercase().startsWith(needle)) 0 else 1 }
                    .thenBy(String.CASE_INSENSITIVE_ORDER) { it }
            )

        if (names.isEmpty()) {
            box.addView(TextView(this).apply {
                text = "Folder customer tidak ditemukan."
                setTextColor(muted)
                gravity = Gravity.CENTER
                setPadding(dp(12), dp(28), dp(12), dp(28))
            })
            return
        }

        names.forEach { name ->
            box.addView(suggestionRow(
                title = name,
                total = PoWidgetFilter.customerOmset(rows, state, name),
                query = query,
                selected = state.customer == name
            ) {
                saveAndFinish(state.copy(customer = name))
            })
        }
    }

    private fun suggestionRow(
        title: String,
        total: Double?,
        query: String,
        selected: Boolean = false,
        dashed: Boolean = false,
        onClick: () -> Unit
    ): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(11), dp(12), dp(11))
            background = rounded(
                if (dashed) accentSoft else surfaceSoft,
                if (selected || dashed) accent else border,
                11
            )
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(7) }
            isClickable = true
            isFocusable = true
            setOnClickListener { onClick() }
        }

        row.addView(TextView(this).apply {
            text = highlighted(title, query)
            textSize = 14f
            setTextColor(Color.BLACK)
            if (selected) setTypeface(typeface, Typeface.BOLD)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })

        if (total != null) {
            row.addView(TextView(this).apply {
                text = "Rp ${PoWidgetFilter.formatRibuan(total)}"
                textSize = 13f
                setTypeface(typeface, Typeface.BOLD)
                setTextColor(Color.BLACK)
            })
        }
        return row
    }

    private fun highlighted(title: String, query: String): CharSequence {
        val needle = query.trim()
        if (needle.isEmpty()) return title
        val index = title.lowercase().indexOf(needle.lowercase())
        if (index < 0) return title
        return SpannableString(title).apply {
            setSpan(
                BackgroundColorSpan(Color.rgb(254, 240, 138)),
                index,
                index + needle.length,
                Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
            )
        }
    }

    private fun chooseFirstSuggestion() {
        val query = searchInput?.text?.toString().orEmpty()
        val needle = query.trim().lowercase()
        val chosen = completionFor(query) ?: PoWidgetFilter.customerNames(rows)
            .filter { it.lowercase().contains(needle) }
            .sortedWith(
                compareBy<String> { if (it.lowercase().startsWith(needle)) 0 else 1 }
                    .thenBy(String.CASE_INSENSITIVE_ORDER) { it }
            )
            .firstOrNull()
        if (chosen != null) {
            saveAndFinish(state.copy(customer = chosen))
        }
    }

    // -----------------------------------------------------------------
    // Bagian bersama
    // -----------------------------------------------------------------

    private fun saveAndFinish(newState: PoWidgetFilter.State) {
        PoWidgetFilter.write(this, newState)
        // V19: setiap filter diterapkan, tutup semua folder.
        // Widget menampilkan folder customer biru saja + totalnya;
        // detail baru muncul sesudah user men-tap satu folder.
        getSharedPreferences(PoWidgetProvider.PREFS_BUKA, MODE_PRIVATE)
            .edit()
            .putStringSet(PoWidgetProvider.PREFS_BUKA, emptySet())
            .putBoolean(PoWidgetProvider.PREFS_V19_RAPI, true)
            .apply()
        PoWidgetProvider.refreshSemua(this)
        finish()
    }

    private fun verticalRoot(): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(14), dp(16), dp(16))
            setBackgroundColor(Color.WHITE)
        }
    }

    private fun header(title: String, showAllDates: Boolean): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(10))
        }
        row.addView(TextView(this).apply {
            text = title
            textSize = 17f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.BLACK)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        if (showAllDates) {
            row.addView(Button(this).apply {
                text = "Semua tanggal"
                textSize = 11f
                isAllCaps = false
                setTextColor(Color.BLACK)
                background = rounded(surfaceSoft, border, 999)
                minWidth = 0
                minHeight = 0
                minimumWidth = 0
                minimumHeight = 0
                setPadding(dp(10), dp(6), dp(10), dp(6))
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply { rightMargin = dp(8) }
                setOnClickListener {
                    saveAndFinish(
                        state.copy(
                            mode = PoWidgetFilter.MODE_ALL,
                            start = null,
                            end = null
                        )
                    )
                }
            })
        }
        row.addView(iconButton("×") { finish() })
        return row
    }

    private fun iconButton(label: String, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            textSize = 18f
            isAllCaps = false
            setTextColor(Color.BLACK)
            background = rounded(surfaceSoft, border, 999)
            minWidth = 0
            minHeight = 0
            minimumWidth = 0
            minimumHeight = 0
            setPadding(0, 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36))
            setOnClickListener { onClick() }
        }
    }

    private fun rounded(fill: Int, stroke: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fill)
            setStroke(dp(1), stroke)
        }
    }

    private fun monthName(month: Int): String {
        return listOf(
            "Januari", "Februari", "Maret", "April", "Mei", "Juni",
            "Juli", "Agustus", "September", "Oktober", "November", "Desember"
        ).getOrElse(month - 1) { "" }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()
}
