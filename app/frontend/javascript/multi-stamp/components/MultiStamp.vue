<template>
  <lb-page>
    <lb-loading-modal v-if="loading" :message="progressMessage" />
    <lb-main-content>
      <b-card bg-variant="dark" text-variant="white">
        <lb-plate-summary
          v-for="plate in plates"
          :key="plate.index"
          :state="plate.state"
          :colour_index="plate.index + 1"
          :plate="plate.plate"
        />
        <lb-plate caption="New Plate" :rows="targetRowsNumber" :columns="targetColumnsNumber" :wells="targetWells" />
      </b-card>
    </lb-main-content>
    <lb-sidebar>
      <b-card header="Add plates" header-tag="h3">
        <b-form-group label="Scan in the plates you wish to use">
          <lb-plate-scan
            v-for="i in sourcePlateNumber"
            :key="i"
            :api="devourApi"
            :label="'Plate ' + i"
            :includes="plateIncludes"
            :fields="plateFields"
            :validators="scanValidation"
            @change="updatePlate(i, $event)"
          />
        </b-form-group>
        <b-alert :model-value="transfersError !== ''" variant="danger">
          {{ transfersError }}
        </b-alert>
        <component
          :is="requestsFilterComponent"
          :requests-with-plates="requestsWithPlates"
          v-bind="requestsFilterProps"
          @change="requestsWithPlatesFiltered = $event"
        />
        <component
          :is="transfersCreatorComponent"
          :default-volume="defaultVolumeNumber"
          :valid-transfers="validTransfers"
          @update:model-value="transfersCreatorObj = $event"
        />
        <lb-tag-plate-scan
          v-if="tagPlateScanUrl"
          :url="tagPlateScanUrl"
          :purpose-uuid="purposeUuid"
          :source-uuids="tagPlateSourceUuids"
          @change="tagPlateBarcode = $event"
        />
        <b-button :disabled="!valid || loading" variant="success" @click="createPlate()"> Create </b-button>
      </b-card>
    </lb-sidebar>
  </lb-page>
</template>

<script>
import LabwareScan from '@/javascript/shared/components/LabwareScan.vue'
import LoadingModal from '@/javascript/shared/components/LoadingModal.vue'
import Plate from '@/javascript/shared/components/Plate.vue'
import {
  checkDuplicates,
  checkSize,
  checkForUnacceptablePlatePurpose,
  checkForPlateOverfull,
  checkMinCountRequests,
} from '@/javascript/shared/components/plateScanValidators.js'
import devourApi from '@/javascript/shared/devourApi.js'
import buildPlateObjs from '@/javascript/shared/plateHelpers.js'
import {
  allWellsFromPlates,
  handleFailedRequest,
  requestIsActive,
  requestsFromPlates,
} from '@/javascript/shared/requestHelpers.js'
import resources from '@/javascript/shared/resources.js'
import { transferPlatesToPlatesCreator } from '@/javascript/shared/transfersCreators.js'
import { transfersFromRequests, transfersFromAllWells } from '@/javascript/shared/transfersLayouts.js'
import MultiStampTransfers from './MultiStampTransfers.vue'
import NullFilter from './NullFilter.vue'
import PlateSummary from './PlateSummary.vue'
import PrimerPanelFilter from './PrimerPanelFilter.vue'
import RequestTypeFilter from './RequestTypeFilter.vue'
import VolumeTransfers from './VolumeTransfers.vue'
import TagPlateScan from './TagPlateScan.vue'
import filterProps from './filterProps.js'
import transfersCreatorsComponentsMap from './transfersCreatorsComponentsMap.js'

export default {
  name: 'MultiStamp',
  components: {
    'lb-plate': Plate,
    'lb-plate-scan': LabwareScan,
    'lb-plate-summary': PlateSummary,
    'lb-loading-modal': LoadingModal,
    'lb-primer-panel-filter': PrimerPanelFilter,
    'lb-null-filter': NullFilter,
    'lb-request-type-filter': RequestTypeFilter,
    'lb-multi-stamp-transfers': MultiStampTransfers,
    'lb-volume-transfers': VolumeTransfers,
    'lb-tag-plate-scan': TagPlateScan,
  },
  props: {
    // Sequencescape API V2 URL
    sequencescapeApi: { type: String, default: 'http://localhost:3000/api/v2' },

    // Limber plate purpose UUID
    purposeUuid: { type: String, required: true },

    // Limber target Asset URL for posting the transfers
    targetUrl: { type: String, required: true },
    tagPlateScanUrl: { type: String, default: '' },

    // Name of the requests filter configuration to use. Requests filters takes
    // an array of requests (requestsWithPlates) and return a filtered array
    // (requestsWithPlatesFiltered).
    // (See configurations in ./filterProps.js)
    requestsFilter: { type: String, required: true },

    // Name of the transfers creator to use. Transfers Creators translates
    // validTransfers into apiTransfers and potentially modify or add
    // parameters to each transfer
    // (See ./transfersCreatorsComponentsMap.js for components name mapping)
    transfersCreator: { type: String, required: true },

    // Name of the transfers layout to use to determine the position of the
    // destination asset (i.e. target well coordinates).
    // (See ../../shared/transfersLayouts.js for details)
    transfersLayout: { type: String, required: true },

    // Target asset number of rows
    targetRows: { type: String, required: true },

    // Target asset number of columns
    targetColumns: { type: String, required: true },

    // Number of source plates
    sourcePlates: { type: String, required: true },

    // Object storing response's redirect URL
    locationObj: {
      default: () => {
        return location
      },
      type: [Object, Location],
    },

    // Default volume to define in the UI for the volume control
    defaultVolume: { type: String, required: false, default: null },

    // Acceptable plate purpose names that can be used as source plates.
    // Defines a prop `acceptablePurposes` that accepts a string. It is optional and
    // defaults to a string representation of an array '[]' if not provided.
    // e.g. "['PurposeA', 'PurposeB']"
    // See computed method acceptablePurposesArray for conversion to array.
    // If present is used in scanValidation to check if the user has scanned an
    // a plate of the correct type.
    acceptablePurposes: { type: String, required: false, default: '[]' },

    // Keys of the request types to transfer, as a JSON array string, used by the
    // 'request-type' requests filter. Other active requests on the source wells
    // are then ignored. See computed method requestTypeKeysArray.
    requestTypeKeys: { type: String, required: false, default: '[]' },

    // Flag to determine whether we should check if the scanned plates have active library requests. It is optional and
    // defaults to 'false' if not provided.
    // Also referenced as require-active-library-requests and require_active_library_requests
    requireActiveLibraryRequests: {
      type: String,
      required: false,
      default: 'false',
    },

    // Flag to transfer all wells with aliquots, regardless of whether they have requests.
    // Defaults to false.
    // Also referenced as transfer-all-wells and transfer_all_wells
    transferAllWells: { type: String, required: false, default: 'false' },
  },
  data() {
    return {
      // Array containing objects with scanned plates, their states and the
      // index of the form input in which they were scanned.
      // Note: Cannot use computed functions as data is invoked before.
      // Initial structure (4 for quadstamp):
      // [
      //   { "index": 0, "plate": null, "state": "empty" },
      //   { "index": 1, "plate": null, "state": "empty" },
      //   ...
      // ]
      plates: buildPlateObjs(Number.parseInt(this.sourcePlates)),

      // Devour API object to deserialise assets from sequencescape API.
      // (See ../../shared/resources.js for details)
      devourApi: devourApi({ apiUrl: this.sequencescapeApi }, resources),

      // Array of filtered requestsWithPlates emitted by the request filter
      requestsWithPlatesFiltered: [],

      // Object containing transfers creator's extraParam function and the
      // state of the transfers (i.e. isValid)
      transfersCreatorObj: {},

      // Flag for toggling loading screen
      loading: false,

      // Message to be shown during loading screen
      progressMessage: '',
      tagPlateBarcode: null,
    }
  },
  computed: {
    defaultVolumeNumber() {
      if (typeof this.defaultVolume === 'undefined' || this.defaultVolume === null) {
        return null
      }
      return Number.parseInt(this.defaultVolume)
    },
    sourcePlateNumber() {
      return Number.parseInt(this.sourcePlates)
    },
    targetRowsNumber() {
      return Number.parseInt(this.targetRows)
    },
    targetColumnsNumber() {
      return Number.parseInt(this.targetColumns)
    },
    requestTypeKeysArray() {
      return JSON.parse(this.requestTypeKeys)
    },
    // Props for the requests filter component, in addition to the requests
    requestsFilterProps() {
      return this.requestsFilter === 'request-type' ? { requestTypeKeys: this.requestTypeKeysArray } : {}
    },
    acceptablePurposesArray() {
      return JSON.parse(this.acceptablePurposes)
    },
    valid() {
      return (
        this.unsuitablePlates.length === 0 && // None of the plates are invalid
        this.validTransfers.length > 0 && // We have at least one transfer
        this.excessTransfers.length === 0 && // No excess transfers
        this.duplicatedTransfers.length === 0 && // No duplicated transfers
        this.transfersCreatorObj.isValid &&
        (!this.tagPlateScanUrl || !!this.tagPlateBarcode)
      )
    },
    tagPlateSourceUuids() {
      return [...new Set(this.validTransfers.map((transfer) => transfer.plateObj.plate.uuid))].sort().join(',')
    },
    validPlates() {
      return this.plates.filter((plate) => plate.state === 'valid')
    },
    unsuitablePlates() {
      return this.plates.filter((plate) => !(plate.state === 'valid' || plate.state === 'empty'))
    },
    requestsWithPlates() {
      const requestsFromPlatesArray = requestsFromPlates(this.validPlates)
      const requestsWithPlatesArray = []
      for (let i = 0; i < requestsFromPlatesArray.length; i++) {
        if (requestIsActive(requestsFromPlatesArray[i].request)) {
          requestsWithPlatesArray.push(requestsFromPlatesArray[i])
        }
      }
      return requestsWithPlatesArray
    },
    allWellsWithAliquots() {
      return allWellsFromPlates(this.validPlates)
    },
    transfers() {
      if (this.transferAllWells === 'true') {
        return transfersFromAllWells(this.allWellsWithAliquots, this.transfersLayout)
      }
      return transfersFromRequests(this.requestsWithPlatesFiltered, this.transfersLayout)
    },
    validTransfers() {
      return this.transfers.valid
    },
    duplicatedTransfers() {
      return this.transfers.duplicated
    },
    excessTransfers() {
      return this.validTransfers.slice(this.targetRowsNumber * this.targetColumnsNumber)
    },
    transfersError() {
      const errorMessages = []
      if (this.duplicatedTransfers.length > 0) {
        let sourceBarcodes = new Set()
        this.duplicatedTransfers.forEach((transfer) => {
          sourceBarcodes.add(transfer.plateObj.plate.labware_barcode.human_barcode)
        })

        const msg =
          'This would result in multiple transfers into the same well. Check if the source plates (' +
          [...sourceBarcodes].join(', ') +
          ') have more than one active submission.'
        errorMessages.push(msg)
      }
      if (this.excessTransfers.length > 0) {
        errorMessages.push('excess transfers')
      }
      return errorMessages.join(' and ')
    },
    transfersCreatorComponent() {
      return transfersCreatorsComponentsMap[this.transfersCreator]
    },
    targetWells() {
      const wells = {}
      for (let i = 0; i < this.validTransfers.length; i++) {
        wells[this.validTransfers[i].targetWell] = {
          colour_index: this.validTransfers[i].plateObj.index + 1,
        }
      }
      return wells
    },
    requestsFilterComponent() {
      return filterProps[this.requestsFilter].requestsFilter
    },
    plateIncludes() {
      return filterProps[this.requestsFilter].plateIncludes
    },
    plateFields() {
      return filterProps[this.requestsFilter].plateFields
    },
    scanValidation() {
      const currPlates = this.plates.map((plateItem) => plateItem.plate)

      const validators = [
        checkSize(12, 8),
        checkDuplicates(currPlates),
        checkForUnacceptablePlatePurpose(this.acceptablePurposesArray),
      ]
      // We can't enforce this check for all multi stamp plates because some may not be the first step of the workflow,
      // and therefore may not have library requests yet. So we make it optional to check if the scanned plates have active library requests.
      if (this.requireActiveLibraryRequests === 'true') {
        validators.push(checkMinCountRequests(1))
      }

      // This check is only applicable if we want to transfer all wells with aliquots from a source plate.
      // We need to check that number of samples in the source plate is not higher than the number of remaining empty destination wells.
      if (this.transferAllWells === 'true') {
        validators.push(
          checkForPlateOverfull(
            this.targetRowsNumber * this.targetColumnsNumber,
            (plate) => this.transfers.valid.filter((t) => t.plateObj.plate.uuid !== plate.uuid).length,
          ),
        )
      }

      return validators
    },
  },
  methods: {
    updatePlate(index, data) {
      this.plates[index - 1] = { ...data, index: index - 1 }
    },
    apiTransfers() {
      return transferPlatesToPlatesCreator(this.validTransfers, this.transfersCreatorObj.extraParams)
    },
    createPlate() {
      this.progressMessage = 'Creating plate...'
      this.loading = true
      let payload = {
        plate: {
          parent_uuid: this.validPlates[0].plate.uuid,
          purpose_uuid: this.purposeUuid,
          transfers: this.apiTransfers(),
          ...(this.tagPlateScanUrl && { tag_plate_barcode: this.tagPlateBarcode }),
        },
      }
      this.$axios({
        method: 'post',
        url: this.targetUrl,
        headers: { 'X-Requested-With': 'XMLHttpRequest' },
        data: payload,
      })
        .then((response) => {
          // Ajax responses automatically follow redirects, which
          // would result in us receiving the full HTML for the child
          // plate here, which we'd then need to inject into the
          // page, and update the history. Instead we don't redirect
          // application/json requests, and redirect the user ourselves.
          this.progressMessage = response.data.message
          this.locationObj.href = response.data.redirect // eslint-disable-line vue/no-mutating-props
        })
        .catch((error) => {
          // Something has gone wrong
          handleFailedRequest(error)
          this.loading = false
        })
    },
  },
}
</script>
