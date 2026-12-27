.pragma library

function formatTime(date, use24h) {
    return Qt.formatTime(date, use24h ? "HH:mm" : "hh:mm AP")
}

function calendar(date, format, requestedLocale) {
    const locale = requestedLocale || Qt.locale()
    const weekday = locale.dayName(date.getDay(), 1).toUpperCase().replace(/\.$/, "")
    if (format === 1 || format === 2) {
        const pattern = format === 1 ? "dd/MM" : "MM/dd"
        return { top: Qt.formatDate(date, "yyyy"), center: Qt.formatDate(date, pattern), bottom: weekday }
    }

    const month = locale.monthName(date.getMonth(), 1).toUpperCase().replace(/\.$/, "")
    return { top: month, center: String(date.getDate()), bottom: weekday }
}
