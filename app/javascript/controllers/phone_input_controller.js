// Country-code phone input — combines a searchable country code dropdown with
// a phone number field. Stores the full E.164 value (+XXXXXXXXXXX) in a hidden
// field for form submission.
//
// Usage: render "shared/components/phone_input", name: "business[sms_number]", value: @business.sms_number
import { Controller } from "@hotwired/stimulus"

// Common country codes — US first, then alphabetical. Each entry: [dial code, country code, country name]
const COUNTRIES = [
  ["+1", "US", "United States"],
  ["+1", "CA", "Canada"],
  ["+44", "GB", "United Kingdom"],
  ["+86", "CN", "China"],
  ["+91", "IN", "India"],
  ["+81", "JP", "Japan"],
  ["+82", "KR", "South Korea"],
  ["+61", "AU", "Australia"],
  ["+49", "DE", "Germany"],
  ["+33", "FR", "France"],
  ["+39", "IT", "Italy"],
  ["+34", "ES", "Spain"],
  ["+55", "BR", "Brazil"],
  ["+52", "MX", "Mexico"],
  ["+7", "RU", "Russia"],
  ["+966", "SA", "Saudi Arabia"],
  ["+971", "AE", "UAE"],
  ["+92", "PK", "Pakistan"],
  ["+880", "BD", "Bangladesh"],
  ["+234", "NG", "Nigeria"],
  ["+63", "PH", "Philippines"],
  ["+84", "VN", "Vietnam"],
  ["+66", "TH", "Thailand"],
  ["+62", "ID", "Indonesia"],
  ["+60", "MY", "Malaysia"],
  ["+65", "SG", "Singapore"],
  ["+90", "TR", "Turkey"],
  ["+48", "PL", "Poland"],
  ["+31", "NL", "Netherlands"],
  ["+46", "SE", "Sweden"],
  ["+47", "NO", "Norway"],
  ["+45", "DK", "Denmark"],
  ["+358", "FI", "Finland"],
  ["+41", "CH", "Switzerland"],
  ["+43", "AT", "Austria"],
  ["+351", "PT", "Portugal"],
  ["+30", "GR", "Greece"],
  ["+353", "IE", "Ireland"],
  ["+64", "NZ", "New Zealand"],
  ["+27", "ZA", "South Africa"],
  ["+20", "EG", "Egypt"],
  ["+972", "IL", "Israel"],
  ["+98", "IR", "Iran"],
  ["+381", "RS", "Serbia"],
  ["+385", "HR", "Croatia"],
  ["+380", "UA", "Ukraine"],
  ["+40", "RO", "Romania"],
  ["+36", "HU", "Hungary"],
  ["+420", "CZ", "Czech Republic"],
  ["+57", "CO", "Colombia"],
  ["+56", "CL", "Chile"],
  ["+51", "PE", "Peru"],
  ["+54", "AR", "Argentina"],
]

export default class extends Controller {
  static targets = ["hidden", "code", "number", "dropdown", "search", "list"]
  static values = {
    selected: { type: String, default: "+1" },
    locked: { type: Boolean, default: false }
  }

  connect() {
    this.open = false
    this.renderOptions()
    this.syncFromHidden()
    this.applyLockedState()

    // Close dropdown on outside click
    this.boundClose = (e) => { if (!this.element.contains(e.target)) this.closeDropdown() }
    document.addEventListener("click", this.boundClose)
  }

  lockedValueChanged() {
    if (this.open !== undefined) this.applyLockedState()
  }

  lockToUS() {
    this.selectedValue = "+1"
    if (this.hasCodeTarget) this.codeTarget.textContent = "+1"
    this.lockedValue = true
    this.applyLockedState()
    this.closeDropdown()
    this.updateHidden()
  }

  unlockCountry() {
    this.lockedValue = false
    this.applyLockedState()
  }

  applyLockedState() {
    if (!this.hasCodeTarget) return

    this.codeTarget.disabled = this.lockedValue
    this.codeTarget.setAttribute("aria-disabled", this.lockedValue ? "true" : "false")
    this.codeTarget.classList.toggle("btn-disabled", this.lockedValue)
    this.codeTarget.classList.toggle("opacity-100", this.lockedValue)
  }

  disconnect() {
    document.removeEventListener("click", this.boundClose)
  }

  // Parse existing value like "+14155550123" into code "+1" and number "4155550123"
  syncFromHidden() {
    const val = this.hiddenTarget.value
    if (!val) return

    // Find the longest matching country code
    let matched = null
    for (const [code] of COUNTRIES) {
      if (val.startsWith(code) && (!matched || code.length > matched.length)) {
        matched = code
      }
    }
    if (matched) {
      this.selectedValue = matched
      if (this.hasCodeTarget) this.codeTarget.textContent = matched
      this.numberTarget.value = val.slice(matched.length)
    } else {
      this.numberTarget.value = val
    }
  }

  toggleDropdown() {
    if (this.lockedValue) return

    this.open ? this.closeDropdown() : this.openDropdown()
  }

  openDropdown() {
    if (!this.hasDropdownTarget) return

    this.open = true
    this.dropdownTarget.classList.remove("hidden")
    if (this.hasSearchTarget) {
      this.searchTarget.value = ""
      this.filterOptions("")
      this.searchTarget.focus()
    }
  }

  closeDropdown() {
    this.open = false
    if (!this.hasDropdownTarget) return

    this.dropdownTarget.classList.add("hidden")
  }

  filterOptions() {
    const query = this.searchTarget.value.toLowerCase()
    this.listTarget.querySelectorAll("[data-code]").forEach(el => {
      const text = el.textContent.toLowerCase()
      el.classList.toggle("hidden", !text.includes(query))
    })
  }

  // Close on Escape from search field
  searchKeydown(event) {
    if (event.key === "Escape") this.closeDropdown()
  }

  select(event) {
    const code = event.currentTarget.dataset.code
    this.selectedValue = code
    if (this.hasCodeTarget) this.codeTarget.textContent = code
    this.closeDropdown()
    this.updateHidden()
    this.numberTarget.focus()
  }

  updateHidden() {
    const digits = this.numberTarget.value.replace(/\D/g, "")
    this.hiddenTarget.value = digits ? `${this.selectedValue}${digits}` : ""

    // Dispatch input event so other controllers (notification-settings) can react
    this.hiddenTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  renderOptions() {
    if (!this.hasListTarget) return
    this.listTarget.innerHTML = COUNTRIES.map(([code, cc, name]) =>
      `<li data-code="${code}" data-action="click->phone-input#select"
           class="flex items-center gap-3 px-3 py-2 cursor-pointer hover:bg-primary/10 active:bg-primary/20 transition-colors text-sm">
        <span class="font-mono text-primary font-semibold w-12 shrink-0">${code}</span>
        <span class="truncate">${name}</span>
        <span class="opacity-40 text-xs ms-auto">${cc}</span>
      </li>`
    ).join("")
  }
}
