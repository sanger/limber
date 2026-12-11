<template>
  <b-form-group label="Tag plate barcode" label-for="tag-quadrant-stamp-barcode">
    <b-form-input
      id="tag-quadrant-stamp-barcode"
      v-model.trim="barcode"
      :state="scanState"
      @input="clearScan"
      @change="commitScan"
      @keydown.enter.prevent="commitScan"
    />
    <div role="status">
      <p v-if="loading">Checking tag plate...</p>
      <p v-else-if="error" class="text-danger">{{ error }}</p>
      <dl v-else-if="qcable">
        <dt>Lot number</dt>
        <dd>{{ qcable.lot_number }}</dd>
        <dt>Template</dt>
        <dd>{{ qcable.tag_layout }}</dd>
        <dt>State</dt>
        <dd>{{ qcable.state }}</dd>
      </dl>
    </div>
  </b-form-group>
</template>

<script>
export default {
  name: 'TagPlateScan',
  props: {
    url: { type: String, required: true },
    purposeUuid: { type: String, required: true },
    sourceUuids: { type: String, required: true },
  },
  emits: ['change'],
  data() {
    return { barcode: '', committedBarcode: '', qcable: null, error: '', loading: false, scanId: 0 }
  },
  computed: {
    scanState() {
      if (this.error) return false
      return this.qcable ? true : null
    },
  },
  watch: {
    sourceUuids() {
      this.lookup()
    },
  },
  methods: {
    clearScan() {
      this.scanId++
      this.committedBarcode = ''
      this.resetResult()
    },
    resetResult() {
      this.qcable = null
      this.error = ''
      this.loading = false
      this.$emit('change', null)
    },
    commitScan() {
      if (this.barcode === this.committedBarcode) return

      this.committedBarcode = this.barcode
      this.lookup()
    },
    async lookup() {
      const scanId = ++this.scanId
      this.resetResult()
      if (!this.committedBarcode) return

      this.loading = true
      try {
        const { data } = await this.$axios.post(this.url, {
          plate: {
            purpose_uuid: this.purposeUuid,
            tag_plate_barcode: this.committedBarcode,
            transfers: this.sourceUuids ? this.sourceUuids.split(',').map((uuid) => ({ source_plate: uuid })) : [],
          },
        })
        if (scanId !== this.scanId) return

        this.qcable = data.qcable
        this.$emit('change', this.committedBarcode)
      } catch (error) {
        if (scanId !== this.scanId) return

        this.error = error.response?.data?.error || 'Could not check the tag plate. Please scan it again.'
        this.committedBarcode = ''
      } finally {
        if (scanId === this.scanId) this.loading = false
      }
    },
  },
}
</script>
