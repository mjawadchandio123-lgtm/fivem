let currentListings = []
let currentConfig = { testDriveFee: 0, sellerSharePercent: 0 }

window.addEventListener('message', (event) => {
  const data = event.data
  if (data.type === 'setListings') {
    currentListings = data.listings || []
    if (data.config) currentConfig = data.config
    renderFees()
    renderListings(currentListings)
  }
})

function post(action, payload) {
  fetch(`https://${GetParentResourceName()}/${action}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: JSON.stringify(payload || {})
  }).catch(e => console.error(e))
}

document.getElementById('refresh').addEventListener('click', () => post('refresh'))
document.getElementById('filter').addEventListener('input', (e) => {
  renderListings(currentListings)
})
document.getElementById('createListing').addEventListener('click', () => {
  const vehicleId = document.getElementById('sellVehicleId').value
  const price = document.getElementById('sellPrice').value
  const desc = document.getElementById('sellDesc').value
  post('createListing', { vehicleId, price, description: desc })
})

function renderFees() {
  const fees = document.getElementById('fees')
  fees.innerText = `Test-drive: $${currentConfig.testDriveFee || 0} · Purchase fee: $${currentConfig.purchaseFee || 0 || 0} · Seller share: ${currentConfig.sellerSharePercent || 0}% · Listing fee: $${currentConfig.listingFee || 0}`
}

function renderListings(listings) {
  const out = document.getElementById('listings')
  out.innerHTML = ''
  const q = document.getElementById('filter').value.toLowerCase()
  if (!listings || listings.length === 0) {
    out.innerHTML = '<div class="empty">No active listings.</div>'
    return
  }

  listings.forEach(l => {
    const model = l.model_name || l.vehicle_id
    if (q && !(`${model} ${l.seller_id}`.toLowerCase().includes(q))) return

    const card = document.createElement('div')
    card.className = 'card'

    const title = document.createElement('div')
    title.className = 'card-title'
    title.innerText = `${model} — $${l.price}`

    const meta = document.createElement('div')
    meta.className = 'card-meta'
    meta.innerHTML = `<strong>Listing ID:</strong> ${l.id} &nbsp; <strong>Seller:</strong> ${l.seller_id}`

    const desc = document.createElement('div')
    desc.className = 'card-desc'
    desc.innerText = l.description || ''

    const actions = document.createElement('div')
    actions.className = 'card-actions'
    const tdBtn = document.createElement('button')
    tdBtn.innerText = 'Test Drive'
    tdBtn.onclick = () => confirmTestDrive(l.id)
    const buyBtn = document.createElement('button')
    buyBtn.className = 'buy'
    buyBtn.innerText = 'Buy'
    buyBtn.onclick = () => confirmBuy(l.id, l.price)

    actions.appendChild(tdBtn)
    actions.appendChild(buyBtn)

    card.appendChild(title)
    card.appendChild(meta)
    card.appendChild(desc)
    card.appendChild(actions)
    out.appendChild(card)
  })
}

// Modal helpers
function showModal(html, onConfirm) {
  const modal = document.getElementById('modal')
  const body = document.getElementById('modal-body')
  const confirm = document.getElementById('modal-confirm')
  const cancel = document.getElementById('modal-cancel')
  body.innerHTML = html
  modal.classList.remove('hidden')
  confirm.onclick = () => { modal.classList.add('hidden'); onConfirm && onConfirm() }
  cancel.onclick = () => { modal.classList.add('hidden') }
}

function confirmTestDrive(listingId) {
  const fee = currentConfig.testDriveFee || 0
  showModal(`<p>Start a test drive for listing <strong>${listingId}</strong>? Fee: <strong>$${fee}</strong></p>`, () => {
    post('testDrive', { listingId })
  })
}

function confirmBuy(listingId, price) {
  const fee = currentConfig.purchaseFee || 0
  const total = Number(price) + Number(fee)
  showModal(`<p>Buy listing <strong>${listingId}</strong> for <strong>$${price}</strong> + fee <strong>$${fee}</strong> = <strong>$${total}</strong>?</p>`, () => {
    post('buy', { listingId })
  })
}

