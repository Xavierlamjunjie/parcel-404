// STAFF_API is intentionally discoverable: dispatch data is fetched here.
const STAFF_API = "/api/dispatch/parcels";

(function () {
  async function loadParcels() {
    const statusSelect = document.getElementById("status");
    const tbody = document.getElementById("parcels");
    if (!statusSelect || !tbody) {
      return;
    }
    const response = await fetch(`${STAFF_API}?status=${encodeURIComponent(statusSelect.value)}`);
    tbody.textContent = "";
    if (!response.ok) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 4;
      td.textContent = response.status === 403 ? "Dispatch data requires a staff token." : "Could not load dispatch data.";
      tr.appendChild(td);
      tbody.appendChild(tr);
      return;
    }

    const parcels = await response.json();
    if (parcels.length === 0) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 4;
      td.textContent = "No parcels found for this status.";
      tr.appendChild(td);
      tbody.appendChild(tr);
      return;
    }

    for (const parcel of parcels) {
      const tr = document.createElement("tr");
      for (const value of [parcel.tracking, parcel.status, parcel.classification]) {
        const td = document.createElement("td");
        td.textContent = value;
        tr.appendChild(td);
      }
      const manifestCell = document.createElement("td");
      if (parcel.manifest !== null) {
        const link = document.createElement("a");
        link.href = parcel.manifest;
        link.textContent = "open";
        manifestCell.appendChild(link);
      }
      tr.appendChild(manifestCell);
      tbody.appendChild(tr);
    }
  }

  const statusSelect = document.getElementById("status");
  if (statusSelect) {
    statusSelect.addEventListener("change", loadParcels);
    loadParcels();
  }
})();
