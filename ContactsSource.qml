import QtQuick 2.12
import QtContacts 5.0

// The phone's contacts, as the Contacts app reads them. Loaded apart, so that
// the phone screen also opens where QtContacts is missing (PC).
ContactModel {
    manager: "galera"
    autoUpdate: true
    sortOrders: SortOrder { detail: ContactDetail.DisplayLabel; field: DisplayLabel.Label }
    function list() {
        var r = []
        for (var i = 0; i < contacts.length; i++) {
            var c = contacts[i], nums = []
            for (var k = 0; k < c.phoneNumbers.length; k++) if (c.phoneNumbers[k].number) nums.push(c.phoneNumbers[k].number)
            if (!nums.length) continue
            var n = c.displayLabel.label || (c.name.firstName + " " + c.name.lastName).trim() || nums[0]
            r.push({ name: n, numbers: nums, fav: c.favorite ? c.favorite.favorite : false })
        }
        return r
    }
}
