
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {

  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "account_details": {
                  Row: {
                    "phone": string | null,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "phone"?: string | null,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "phone"?: string | null,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [

                  ]
                },"billing_plans": {
                  Row: {
                    "id": string,"max_customers": number | null,"max_estimates": number | null,"max_jobs": number | null,"max_leads": number | null,"max_members": number | null,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id": string,"max_customers"?: number | null,"max_estimates"?: number | null,"max_jobs"?: number | null,"max_leads"?: number | null,"max_members"?: number | null,"name": string
                  }
                  Update: {
                    "id"?: string,"max_customers"?: number | null,"max_estimates"?: number | null,"max_jobs"?: number | null,"max_leads"?: number | null,"max_members"?: number | null,"name"?: string
                  }
                  Relationships: [

                  ]
                },"catalog_item_images": {
                  Row: {
                    "alt_text": string,"created_at": string,"file_extension": string,"id": string,"item_id": string,"object_path": string | null,"organization_id": string,"position": number,"updated_at": string,"working_draft_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "alt_text"?: string,"created_at"?: string,"file_extension": string,"id"?: string,"item_id": string,"object_path"?: never,"organization_id": string,"position"?: number,"updated_at"?: string,"working_draft_id"?: string | null
                  }
                  Update: {
                    "alt_text"?: string,"created_at"?: string,"file_extension"?: string,"id"?: string,"item_id"?: string,"object_path"?: never,"organization_id"?: string,"position"?: number,"updated_at"?: string,"working_draft_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_image_working_draft_fk"
      columns: ["working_draft_id","item_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_item_working_drafts"
      referencedColumns: ["id","item_id","organization_id"]
    },{
      foreignKeyName: "catalog_item_images_item_fk"
      columns: ["item_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_items"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"catalog_item_sections": {
                  Row: {
                    "content": NonNullable<Json>,"created_at": string,"id": string,"item_id": string,"kind": string,"organization_id": string,"position": number,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "content": NonNullable<Json>,"created_at"?: string,"id"?: string,"item_id": string,"kind": string,"organization_id": string,"position"?: number,"title": string,"updated_at"?: string
                  }
                  Update: {
                    "content"?: NonNullable<Json>,"created_at"?: string,"id"?: string,"item_id"?: string,"kind"?: string,"organization_id"?: string,"position"?: number,"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_section_item_same_organization"
      columns: ["item_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_items"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"catalog_item_working_drafts": {
                  Row: {
                    "base_snapshot": NonNullable<Json>,"created_at": string,"created_by": string | null,"id": string,"images": NonNullable<Json>,"item_data": NonNullable<Json>,"item_id": string,"organization_id": string,"revision": number,"sections": NonNullable<Json>,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "base_snapshot": NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"id"?: string,"images": NonNullable<Json>,"item_data": NonNullable<Json>,"item_id": string,"organization_id": string,"revision"?: number,"sections": NonNullable<Json>,"updated_at"?: string
                  }
                  Update: {
                    "base_snapshot"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"id"?: string,"images"?: NonNullable<Json>,"item_data"?: NonNullable<Json>,"item_id"?: string,"organization_id"?: string,"revision"?: number,"sections"?: NonNullable<Json>,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_working_draft_item_fk"
      columns: ["item_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_items"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"catalog_items": {
                  Row: {
                    "attributes": NonNullable<Json>,"created_at": string,"currency": string,"id": string,"name": string,"organization_id": string,"price_cents": number | null,"price_mode": string,"published_at": string | null,"slug": string,"status": string,"summary": string | null,"template_version_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attributes"?: NonNullable<Json>,"created_at"?: string,"currency"?: string,"id"?: string,"name": string,"organization_id": string,"price_cents"?: number | null,"price_mode"?: string,"published_at"?: string | null,"slug": string,"status"?: string,"summary"?: string | null,"template_version_id": string,"updated_at"?: string
                  }
                  Update: {
                    "attributes"?: NonNullable<Json>,"created_at"?: string,"currency"?: string,"id"?: string,"name"?: string,"organization_id"?: string,"price_cents"?: number | null,"price_mode"?: string,"published_at"?: string | null,"slug"?: string,"status"?: string,"summary"?: string | null,"template_version_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_item_template_same_organization"
      columns: ["template_version_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_template_versions"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "catalog_items_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"catalog_template_versions": {
                  Row: {
                    "created_at": string,"fields": NonNullable<Json>,"id": string,"organization_id": string,"status": string,"template_id": string,"updated_at": string,"version_number": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"fields"?: NonNullable<Json>,"id"?: string,"organization_id": string,"status"?: string,"template_id": string,"updated_at"?: string,"version_number": number
                  }
                  Update: {
                    "created_at"?: string,"fields"?: NonNullable<Json>,"id"?: string,"organization_id"?: string,"status"?: string,"template_id"?: string,"updated_at"?: string,"version_number"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_version_template_same_organization"
      columns: ["template_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_templates"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"catalog_templates": {
                  Row: {
                    "archived_at": string | null,"created_at": string,"description": string | null,"id": string,"kind": string,"name": string,"organization_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"created_at"?: string,"description"?: string | null,"id"?: string,"kind": string,"name": string,"organization_id": string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"created_at"?: string,"description"?: string | null,"id"?: string,"kind"?: string,"name"?: string,"organization_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_templates_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"catalog_website_connections": {
                  Row: {
                    "api_key_hash": string,"created_at": string,"enabled": boolean,"id": string,"name": string,"organization_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "api_key_hash": string,"created_at"?: string,"enabled"?: boolean,"id"?: string,"name": string,"organization_id": string,"updated_at"?: string
                  }
                  Update: {
                    "api_key_hash"?: string,"created_at"?: string,"enabled"?: boolean,"id"?: string,"name"?: string,"organization_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "catalog_website_connections_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_digital_assets": {
                  Row: {
                    "asset_key": string,"bucket_id": string,"content_type": string,"created_at": string,"file_name": string,"id": string,"object_path": string | null,"organization_id": string,"sha256": string,"size_bytes": number,"status": string,"updated_at": string,"version_number": number
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_key"?: string,"bucket_id"?: string,"content_type": string,"created_at"?: string,"file_name": string,"id"?: string,"object_path"?: never,"organization_id": string,"sha256": string,"size_bytes": number,"status"?: string,"updated_at"?: string,"version_number"?: number
                  }
                  Update: {
                    "asset_key"?: string,"bucket_id"?: string,"content_type"?: string,"created_at"?: string,"file_name"?: string,"id"?: string,"object_path"?: never,"organization_id"?: string,"sha256"?: string,"size_bytes"?: number,"status"?: string,"updated_at"?: string,"version_number"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_digital_assets_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_entitlements": {
                  Row: {
                    "activated_at": string | null,"asset_id": string,"created_at": string,"expires_at": string | null,"id": string,"order_item_id": string,"organization_id": string,"revoked_at": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "activated_at"?: string | null,"asset_id": string,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"order_item_id": string,"organization_id": string,"revoked_at"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "activated_at"?: string | null,"asset_id"?: string,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"order_item_id"?: string,"organization_id"?: string,"revoked_at"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_entitlements_asset_id_organization_id_fkey"
      columns: ["asset_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_digital_assets"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_entitlements_order_item_id_organization_id_fkey"
      columns: ["order_item_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_order_items"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_fulfillments": {
                  Row: {
                    "created_at": string,"external_order_ref": string | null,"fulfillment_type": string,"id": string,"idempotency_key": string,"order_item_id": string,"organization_id": string,"quantity": number,"status": string,"supplier_id": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"external_order_ref"?: string | null,"fulfillment_type": string,"id"?: string,"idempotency_key"?: string,"order_item_id": string,"organization_id": string,"quantity": number,"status"?: string,"supplier_id"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"external_order_ref"?: string | null,"fulfillment_type"?: string,"id"?: string,"idempotency_key"?: string,"order_item_id"?: string,"organization_id"?: string,"quantity"?: number,"status"?: string,"supplier_id"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_fulfillments_order_item_id_organization_id_fkey"
      columns: ["order_item_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_order_items"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_fulfillments_supplier_id_organization_id_fkey"
      columns: ["supplier_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_suppliers"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_idempotency_requests": {
                  Row: {
                    "created_at": string,"id": string,"idempotency_key": string,"operation": string,"order_id": string,"organization_id": string,"request_payload": NonNullable<Json>,"storefront_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"idempotency_key": string,"operation": string,"order_id": string,"organization_id": string,"request_payload": NonNullable<Json>,"storefront_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"idempotency_key"?: string,"operation"?: string,"order_id"?: string,"organization_id"?: string,"request_payload"?: NonNullable<Json>,"storefront_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_idempotency_requests_order_id_organization_id_fkey"
      columns: ["order_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_orders"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_idempotency_requests_storefront_id_organization_i_fkey"
      columns: ["storefront_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_storefronts"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_order_items": {
                  Row: {
                    "attributes_snapshot": NonNullable<Json>,"created_at": string,"currency": string,"fulfillment_type": string,"id": string,"line_total_cents": number | null,"order_id": string,"organization_id": string,"product_name": string,"quantity": number,"sku": string,"source_catalog_item_id": string,"source_variant_id": string,"unit_price_cents": number,"variant_name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attributes_snapshot"?: NonNullable<Json>,"created_at"?: string,"currency"?: string,"fulfillment_type": string,"id"?: string,"line_total_cents"?: never,"order_id": string,"organization_id": string,"product_name": string,"quantity": number,"sku": string,"source_catalog_item_id": string,"source_variant_id": string,"unit_price_cents": number,"variant_name": string
                  }
                  Update: {
                    "attributes_snapshot"?: NonNullable<Json>,"created_at"?: string,"currency"?: string,"fulfillment_type"?: string,"id"?: string,"line_total_cents"?: never,"order_id"?: string,"organization_id"?: string,"product_name"?: string,"quantity"?: number,"sku"?: string,"source_catalog_item_id"?: string,"source_variant_id"?: string,"unit_price_cents"?: number,"variant_name"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_order_items_order_id_organization_id_fkey"
      columns: ["order_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_orders"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_orders": {
                  Row: {
                    "created_at": string,"currency": string,"customer_email": string,"customer_name": string | null,"discount_cents": number,"id": string,"order_number": string,"organization_id": string,"shipping_cents": number,"status": string,"storefront_id": string,"subtotal_cents": number,"tax_cents": number,"total_cents": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"currency"?: string,"customer_email": string,"customer_name"?: string | null,"discount_cents"?: number,"id"?: string,"order_number": string,"organization_id": string,"shipping_cents"?: number,"status"?: string,"storefront_id": string,"subtotal_cents"?: number,"tax_cents"?: number,"total_cents"?: number,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"currency"?: string,"customer_email"?: string,"customer_name"?: string | null,"discount_cents"?: number,"id"?: string,"order_number"?: string,"organization_id"?: string,"shipping_cents"?: number,"status"?: string,"storefront_id"?: string,"subtotal_cents"?: number,"tax_cents"?: number,"total_cents"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_orders_storefront_id_organization_id_fkey"
      columns: ["storefront_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_storefronts"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_outbox": {
                  Row: {
                    "created_at": string,"id": string,"operation": string,"operation_key": string,"order_id": string,"organization_id": string,"payload": NonNullable<Json>,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"operation": string,"operation_key": string,"order_id": string,"organization_id": string,"payload"?: NonNullable<Json>,"status"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"operation"?: string,"operation_key"?: string,"order_id"?: string,"organization_id"?: string,"payload"?: NonNullable<Json>,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_outbox_order_id_organization_id_fkey"
      columns: ["order_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_orders"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_payments": {
                  Row: {
                    "amount_cents": number,"created_at": string,"currency": string,"id": string,"order_id": string,"organization_id": string,"provider": string,"provider_account_ref": string,"provider_payment_ref": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents": number,"created_at"?: string,"currency"?: string,"id"?: string,"order_id": string,"organization_id": string,"provider": string,"provider_account_ref": string,"provider_payment_ref": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "amount_cents"?: number,"created_at"?: string,"currency"?: string,"id"?: string,"order_id"?: string,"organization_id"?: string,"provider"?: string,"provider_account_ref"?: string,"provider_payment_ref"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_payments_order_id_organization_id_fkey"
      columns: ["order_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_orders"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_products": {
                  Row: {
                    "catalog_item_id": string,"created_at": string,"id": string,"organization_id": string,"status": string,"storefront_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "catalog_item_id": string,"created_at"?: string,"id"?: string,"organization_id": string,"status"?: string,"storefront_id": string,"updated_at"?: string
                  }
                  Update: {
                    "catalog_item_id"?: string,"created_at"?: string,"id"?: string,"organization_id"?: string,"status"?: string,"storefront_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_products_catalog_item_id_organization_id_fkey"
      columns: ["catalog_item_id","organization_id"]
isOneToOne: false
      referencedRelation: "catalog_items"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_products_storefront_id_organization_id_fkey"
      columns: ["storefront_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_storefronts"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_provider_events": {
                  Row: {
                    "environment": string,"event_type": string,"id": string,"organization_id": string,"payload_sha256": string,"provider": string,"provider_account_ref": string,"provider_event_ref": string,"received_at": string,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "environment"?: string,"event_type": string,"id"?: string,"organization_id": string,"payload_sha256": string,"provider": string,"provider_account_ref": string,"provider_event_ref": string,"received_at"?: string,"status"?: string
                  }
                  Update: {
                    "environment"?: string,"event_type"?: string,"id"?: string,"organization_id"?: string,"payload_sha256"?: string,"provider"?: string,"provider_account_ref"?: string,"provider_event_ref"?: string,"received_at"?: string,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_provider_events_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_shipments": {
                  Row: {
                    "carrier": string | null,"created_at": string,"delivered_at": string | null,"fulfillment_id": string,"id": string,"organization_id": string,"shipped_at": string | null,"status": string,"tracking_number": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "carrier"?: string | null,"created_at"?: string,"delivered_at"?: string | null,"fulfillment_id": string,"id"?: string,"organization_id": string,"shipped_at"?: string | null,"status"?: string,"tracking_number"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "carrier"?: string | null,"created_at"?: string,"delivered_at"?: string | null,"fulfillment_id"?: string,"id"?: string,"organization_id"?: string,"shipped_at"?: string | null,"status"?: string,"tracking_number"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_shipments_fulfillment_id_organization_id_fkey"
      columns: ["fulfillment_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_fulfillments"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_storage_allocations": {
                  Row: {
                    "created_at": string,"enabled": boolean,"max_bytes": number,"organization_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"enabled"?: boolean,"max_bytes"?: number,"organization_id": string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"enabled"?: boolean,"max_bytes"?: number,"organization_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_storage_allocations_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: true
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_storefronts": {
                  Row: {
                    "created_at": string,"currency": string,"fulfillment_country": string,"id": string,"merchant_mode": string,"name": string,"organization_id": string,"slug": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"currency"?: string,"fulfillment_country"?: string,"id"?: string,"merchant_mode"?: string,"name": string,"organization_id": string,"slug": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"currency"?: string,"fulfillment_country"?: string,"id"?: string,"merchant_mode"?: string,"name"?: string,"organization_id"?: string,"slug"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_storefronts_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_supplier_skus": {
                  Row: {
                    "created_at": string,"currency": string,"external_product_ref": string,"external_variant_ref": string,"id": string,"organization_id": string,"status": string,"supplier_id": string,"unit_cost_cents": number | null,"updated_at": string,"variant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"currency"?: string,"external_product_ref": string,"external_variant_ref": string,"id"?: string,"organization_id": string,"status"?: string,"supplier_id": string,"unit_cost_cents"?: number | null,"updated_at"?: string,"variant_id": string
                  }
                  Update: {
                    "created_at"?: string,"currency"?: string,"external_product_ref"?: string,"external_variant_ref"?: string,"id"?: string,"organization_id"?: string,"status"?: string,"supplier_id"?: string,"unit_cost_cents"?: number | null,"updated_at"?: string,"variant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_supplier_skus_supplier_id_organization_id_fkey"
      columns: ["supplier_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_suppliers"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_supplier_skus_variant_id_organization_id_fkey"
      columns: ["variant_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_variants"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_suppliers": {
                  Row: {
                    "created_at": string,"external_account_ref": string,"id": string,"name": string,"organization_id": string,"provider": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"external_account_ref": string,"id"?: string,"name": string,"organization_id": string,"provider": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"external_account_ref"?: string,"id"?: string,"name"?: string,"organization_id"?: string,"provider"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_suppliers_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"commerce_variant_assets": {
                  Row: {
                    "asset_id": string,"created_at": string,"id": string,"organization_id": string,"variant_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"created_at"?: string,"id"?: string,"organization_id": string,"variant_id": string
                  }
                  Update: {
                    "asset_id"?: string,"created_at"?: string,"id"?: string,"organization_id"?: string,"variant_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_variant_assets_asset_id_organization_id_fkey"
      columns: ["asset_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_digital_assets"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "commerce_variant_assets_variant_id_organization_id_fkey"
      columns: ["variant_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_variants"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"commerce_variants": {
                  Row: {
                    "attributes": NonNullable<Json>,"availability": string,"created_at": string,"currency": string,"fulfillment_type": string,"id": string,"name": string,"organization_id": string,"price_cents": number,"product_id": string,"sku": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attributes"?: NonNullable<Json>,"availability"?: string,"created_at"?: string,"currency"?: string,"fulfillment_type": string,"id"?: string,"name": string,"organization_id": string,"price_cents": number,"product_id": string,"sku": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "attributes"?: NonNullable<Json>,"availability"?: string,"created_at"?: string,"currency"?: string,"fulfillment_type"?: string,"id"?: string,"name"?: string,"organization_id"?: string,"price_cents"?: number,"product_id"?: string,"sku"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_variants_product_id_organization_id_fkey"
      columns: ["product_id","organization_id"]
isOneToOne: false
      referencedRelation: "commerce_products"
      referencedColumns: ["id","organization_id"]
    }
                  ]
},"customer_activities": {
                  Row: {
                    "content": string,"created_at": string,"created_by": string,"customer_id": string,"id": string,"organization_id": string,"type": string
                  }
                  ComputedFields: never
                  Insert: {
                    "content": string,"created_at"?: string,"created_by": string,"customer_id": string,"id"?: string,"organization_id": string,"type": string
                  }
                  Update: {
                    "content"?: string,"created_at"?: string,"created_by"?: string,"customer_id"?: string,"id"?: string,"organization_id"?: string,"type"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "customer_activities_customer_fk"
      columns: ["customer_id","organization_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "customer_activities_organization_fk"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"customers": {
                  Row: {
                    "created_at": string,"deleted_at": string | null,"email": string | null,"id": string,"lead_id": string | null,"name": string,"notes": string | null,"organization_id": string,"phone": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"lead_id"?: string | null,"name": string,"notes"?: string | null,"organization_id": string,"phone"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"lead_id"?: string | null,"name"?: string,"notes"?: string | null,"organization_id"?: string,"phone"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "customers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customers_lead_same_organization"
      columns: ["lead_id","organization_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "customers_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"employees": {
                  Row: {
                    "created_at": string,"email": string | null,"id": string,"job_title": string | null,"membership_id": string | null,"name": string,"organization_id": string,"phone": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"email"?: string | null,"id"?: string,"job_title"?: string | null,"membership_id"?: string | null,"name": string,"organization_id": string,"phone"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"email"?: string | null,"id"?: string,"job_title"?: string | null,"membership_id"?: string | null,"name"?: string,"organization_id"?: string,"phone"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "employees_membership_same_org_fkey"
      columns: ["organization_id","membership_id"]
isOneToOne: true
      referencedRelation: "organization_members"
      referencedColumns: ["organization_id","id"]
    },{
      foreignKeyName: "employees_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"estimate_items": {
                  Row: {
                    "created_at": string,"description": string,"estimate_id": string,"id": string,"organization_id": string,"position": number,"quantity": number,"unit_price_cents": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"description": string,"estimate_id": string,"id"?: string,"organization_id": string,"position"?: number,"quantity"?: number,"unit_price_cents"?: number
                  }
                  Update: {
                    "created_at"?: string,"description"?: string,"estimate_id"?: string,"id"?: string,"organization_id"?: string,"position"?: number,"quantity"?: number,"unit_price_cents"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "estimate_items_estimate_same_organization"
      columns: ["estimate_id","organization_id"]
isOneToOne: false
      referencedRelation: "estimates"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"estimates": {
                  Row: {
                    "created_at": string,"customer_id": string,"id": string,"notes": string | null,"organization_id": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"customer_id": string,"id"?: string,"notes"?: string | null,"organization_id": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"customer_id"?: string,"id"?: string,"notes"?: string | null,"organization_id"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "estimates_customer_same_organization"
      columns: ["customer_id","organization_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "estimates_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"job_employee_assignments": {
                  Row: {
                    "created_at": string,"employee_id": string,"job_id": string,"organization_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"employee_id": string,"job_id": string,"organization_id": string
                  }
                  Update: {
                    "created_at"?: string,"employee_id"?: string,"job_id"?: string,"organization_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_employee_assignments_employee_same_org_fkey"
      columns: ["organization_id","employee_id"]
isOneToOne: false
      referencedRelation: "employees"
      referencedColumns: ["organization_id","id"]
    },{
      foreignKeyName: "job_employee_assignments_job_same_org_fkey"
      columns: ["job_id","organization_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "job_employee_assignments_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs": {
                  Row: {
                    "completed_at": string | null,"created_at": string,"creation_request_id": string | null,"customer_id": string,"description": string | null,"estimate_id": string | null,"id": string,"organization_id": string,"scheduled_end": string | null,"scheduled_start": string | null,"status": string,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "completed_at"?: string | null,"created_at"?: string,"creation_request_id"?: string | null,"customer_id": string,"description"?: string | null,"estimate_id"?: string | null,"id"?: string,"organization_id": string,"scheduled_end"?: string | null,"scheduled_start"?: string | null,"status"?: string,"title": string,"updated_at"?: string
                  }
                  Update: {
                    "completed_at"?: string | null,"created_at"?: string,"creation_request_id"?: string | null,"customer_id"?: string,"description"?: string | null,"estimate_id"?: string | null,"id"?: string,"organization_id"?: string,"scheduled_end"?: string | null,"scheduled_start"?: string | null,"status"?: string,"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "jobs_customer_same_organization"
      columns: ["customer_id","organization_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "jobs_estimate_same_organization"
      columns: ["estimate_id","organization_id"]
isOneToOne: false
      referencedRelation: "estimates"
      referencedColumns: ["id","organization_id"]
    },{
      foreignKeyName: "jobs_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"leads": {
                  Row: {
                    "created_at": string,"deleted_at": string | null,"email": string | null,"id": string,"name": string,"notes": string | null,"organization_id": string,"phone": string | null,"source": string,"source_form_id": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"name": string,"notes"?: string | null,"organization_id": string,"phone"?: string | null,"source"?: string,"source_form_id"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"name"?: string,"notes"?: string | null,"organization_id"?: string,"phone"?: string | null,"source"?: string,"source_form_id"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "leads_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_source_form_workspace_fkey"
      columns: ["source_form_id","organization_id"]
isOneToOne: false
      referencedRelation: "organization_lead_forms"
      referencedColumns: ["id","organization_id"]
    }
                  ]
                },"organization_benefits": {
                  Row: {
                    "created_at": string,"maintenance_ends_at": string | null,"maintenance_starts_at": string | null,"organization_id": string,"partner_granted_at": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"maintenance_ends_at"?: string | null,"maintenance_starts_at"?: string | null,"organization_id": string,"partner_granted_at"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"maintenance_ends_at"?: string | null,"maintenance_starts_at"?: string | null,"organization_id"?: string,"partner_granted_at"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "organization_benefits_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: true
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"organization_lead_forms": {
                  Row: {
                    "created_at": string,"enabled": boolean,"id": string,"organization_id": string,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"enabled"?: boolean,"id"?: string,"organization_id": string,"title"?: string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"enabled"?: boolean,"id"?: string,"organization_id"?: string,"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "organization_lead_forms_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: true
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"organization_members": {
                  Row: {
                    "created_at": string,"id": string,"organization_id": string,"role": string,"status": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"organization_id": string,"role"?: string,"status"?: string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"organization_id"?: string,"role"?: string,"status"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "organization_members_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"organization_subscriptions": {
                  Row: {
                    "created_at": string,"organization_id": string,"plan_id": string,"status": string,"stripe_customer_id": string | null,"stripe_price_id": string | null,"stripe_subscription_id": string | null,"stripe_subscription_status": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"organization_id": string,"plan_id"?: string,"status"?: string,"stripe_customer_id"?: string | null,"stripe_price_id"?: string | null,"stripe_subscription_id"?: string | null,"stripe_subscription_status"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"organization_id"?: string,"plan_id"?: string,"status"?: string,"stripe_customer_id"?: string | null,"stripe_price_id"?: string | null,"stripe_subscription_id"?: string | null,"stripe_subscription_status"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "organization_subscriptions_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: true
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "organization_subscriptions_plan_id_fkey"
      columns: ["plan_id"]
isOneToOne: false
      referencedRelation: "billing_plans"
      referencedColumns: ["id"]
    }
                  ]
                },"organizations": {
                  Row: {
                    "address": string | null,"created_at": string,"email": string | null,"id": string,"name": string,"phone": string | null,"slug": string,"timezone": string,"updated_at": string,"website": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"name": string,"phone"?: string | null,"slug": string,"timezone"?: string,"updated_at"?: string,"website"?: string | null
                  }
                  Update: {
                    "address"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"name"?: string,"phone"?: string | null,"slug"?: string,"timezone"?: string,"updated_at"?: string,"website"?: string | null
                  }
                  Relationships: [

                  ]
                },"platform_admin_audit_logs": {
                  Row: {
                    "action": string,"actor_user_id": string,"created_at": string,"id": number,"new_values": Json | null,"organization_id": string,"previous_values": Json | null
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_user_id": string,"created_at"?: string,"id"?: never,"new_values"?: Json | null,"organization_id": string,"previous_values"?: Json | null
                  }
                  Update: {
                    "action"?: string,"actor_user_id"?: string,"created_at"?: string,"id"?: never,"new_values"?: Json | null,"organization_id"?: string,"previous_values"?: Json | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_admin_audit_logs_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"platform_admins": {
                  Row: {
                    "created_at": string,"role": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"role": string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"role"?: string,"user_id"?: string
                  }
                  Relationships: [

                  ]
                },"product_feedback": {
                  Row: {
                    "category": string,"created_at": string,"description": string,"id": string,"organization_id": string,"priority": string,"resolved_at": string | null,"status": string,"submitted_by": string,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "category": string,"created_at"?: string,"description": string,"id"?: string,"organization_id": string,"priority"?: string,"resolved_at"?: string | null,"status"?: string,"submitted_by": string,"title": string,"updated_at"?: string
                  }
                  Update: {
                    "category"?: string,"created_at"?: string,"description"?: string,"id"?: string,"organization_id"?: string,"priority"?: string,"resolved_at"?: string | null,"status"?: string,"submitted_by"?: string,"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "product_feedback_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"profiles": {
                  Row: {
                    "avatar_url": string | null,"created_at": string,"first_name": string | null,"id": string,"last_name": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "avatar_url"?: string | null,"created_at"?: string,"first_name"?: string | null,"id": string,"last_name"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "avatar_url"?: string | null,"created_at"?: string,"first_name"?: string | null,"id"?: string,"last_name"?: string | null,"updated_at"?: string
                  }
                  Relationships: [

                  ]
                },"stripe_checkout_reservations": {
                  Row: {
                    "created_at": string,"id": string,"organization_id": string,"plan_id": string,"status": string,"stripe_session_id": string | null,"stripe_subscription_id": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"organization_id": string,"plan_id": string,"status"?: string,"stripe_session_id"?: string | null,"stripe_subscription_id"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"organization_id"?: string,"plan_id"?: string,"status"?: string,"stripe_session_id"?: string | null,"stripe_subscription_id"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "stripe_checkout_reservations_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "stripe_checkout_reservations_plan_id_fkey"
      columns: ["plan_id"]
isOneToOne: false
      referencedRelation: "billing_plans"
      referencedColumns: ["id"]
    }
                  ]
                },"stripe_subscription_changes": {
                  Row: {
                    "change_type": string,"created_at": string,"effective_at": string | null,"from_plan_id": string,"id": string,"organization_id": string,"status": string,"stripe_invoice_id": string | null,"stripe_schedule_id": string | null,"stripe_subscription_id": string,"to_plan_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "change_type": string,"created_at"?: string,"effective_at"?: string | null,"from_plan_id": string,"id"?: string,"organization_id": string,"status"?: string,"stripe_invoice_id"?: string | null,"stripe_schedule_id"?: string | null,"stripe_subscription_id": string,"to_plan_id": string,"updated_at"?: string
                  }
                  Update: {
                    "change_type"?: string,"created_at"?: string,"effective_at"?: string | null,"from_plan_id"?: string,"id"?: string,"organization_id"?: string,"status"?: string,"stripe_invoice_id"?: string | null,"stripe_schedule_id"?: string | null,"stripe_subscription_id"?: string,"to_plan_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "stripe_subscription_changes_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_activities": {
                  Row: {
                    "category": string,"client_visible": boolean,"completed_at": string | null,"created_at": string,"created_by": string | null,"description": string,"due_on": string | null,"id": string,"report_month": string,"request_id": string | null,"source": string,"status": string,"template_id": string | null,"title": string,"updated_at": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "category"?: string,"client_visible"?: boolean,"completed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"description"?: string,"due_on"?: string | null,"id"?: string,"report_month": string,"request_id"?: string | null,"source": string,"status"?: string,"template_id"?: string | null,"title": string,"updated_at"?: string,"website_id": string
                  }
                  Update: {
                    "category"?: string,"client_visible"?: boolean,"completed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"description"?: string,"due_on"?: string | null,"id"?: string,"report_month"?: string,"request_id"?: string | null,"source"?: string,"status"?: string,"template_id"?: string | null,"title"?: string,"updated_at"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_activities_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_activity_request_website_fk"
      columns: ["request_id","website_id"]
isOneToOne: false
      referencedRelation: "wm_requests"
      referencedColumns: ["id","website_id"]
    },{
      foreignKeyName: "wm_activity_template_website_fk"
      columns: ["template_id","website_id"]
isOneToOne: false
      referencedRelation: "wm_maintenance_templates"
      referencedColumns: ["id","website_id"]
    }
                  ]
                },"wm_maintenance_billing_periods": {
                  Row: {
                    "amount_due_cents": number,"created_at": string,"currency": string,"due_on": string,"id": string,"report_month": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_due_cents": number,"created_at"?: string,"currency"?: string,"due_on": string,"id"?: string,"report_month": string,"website_id": string
                  }
                  Update: {
                    "amount_due_cents"?: number,"created_at"?: string,"currency"?: string,"due_on"?: string,"id"?: string,"report_month"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_maintenance_billing_periods_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_maintenance_plans"
      referencedColumns: ["website_id"]
    }
                  ]
                },"wm_maintenance_payments": {
                  Row: {
                    "amount_cents": number,"billing_period_id": string,"created_at": string,"id": string,"kind": string,"paid_on": string,"recorded_by": string | null,"reference": string,"source": string,"void_reason": string | null,"voided_at": string | null,"voided_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents": number,"billing_period_id": string,"created_at"?: string,"id": string,"kind": string,"paid_on": string,"recorded_by"?: string | null,"reference"?: string,"source": string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Update: {
                    "amount_cents"?: number,"billing_period_id"?: string,"created_at"?: string,"id"?: string,"kind"?: string,"paid_on"?: string,"recorded_by"?: string | null,"reference"?: string,"source"?: string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_maintenance_payments_billing_period_id_fkey"
      columns: ["billing_period_id"]
isOneToOne: false
      referencedRelation: "wm_maintenance_billing_periods"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_maintenance_plans": {
                  Row: {
                    "agreement_terms": string,"collection_method": string,"created_at": string,"currency": string,"monthly_amount_cents": number,"name": string,"starts_on": string,"status": string,"updated_at": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "agreement_terms"?: string,"collection_method"?: string,"created_at"?: string,"currency"?: string,"monthly_amount_cents": number,"name": string,"starts_on": string,"status"?: string,"updated_at"?: string,"website_id": string
                  }
                  Update: {
                    "agreement_terms"?: string,"collection_method"?: string,"created_at"?: string,"currency"?: string,"monthly_amount_cents"?: number,"name"?: string,"starts_on"?: string,"status"?: string,"updated_at"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_maintenance_plans_website_id_fkey"
      columns: ["website_id"]
isOneToOne: true
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_maintenance_templates": {
                  Row: {
                    "category": string,"client_visible": boolean,"created_at": string,"created_by": string | null,"description": string,"id": string,"paused": boolean,"starts_month": string,"title": string,"updated_at": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "category"?: string,"client_visible"?: boolean,"created_at"?: string,"created_by"?: string | null,"description"?: string,"id"?: string,"paused"?: boolean,"starts_month": string,"title": string,"updated_at"?: string,"website_id": string
                  }
                  Update: {
                    "category"?: string,"client_visible"?: boolean,"created_at"?: string,"created_by"?: string | null,"description"?: string,"id"?: string,"paused"?: boolean,"starts_month"?: string,"title"?: string,"updated_at"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_maintenance_templates_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_monthly_recaps": {
                  Row: {
                    "completed_items": NonNullable<Json>,"generated_at": string,"id": string,"open_items": NonNullable<Json>,"published_at": string | null,"release_items": NonNullable<Json>,"report_month": string,"status": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "completed_items"?: NonNullable<Json>,"generated_at"?: string,"id"?: string,"open_items"?: NonNullable<Json>,"published_at"?: string | null,"release_items"?: NonNullable<Json>,"report_month": string,"status"?: string,"website_id": string
                  }
                  Update: {
                    "completed_items"?: NonNullable<Json>,"generated_at"?: string,"id"?: string,"open_items"?: NonNullable<Json>,"published_at"?: string | null,"release_items"?: NonNullable<Json>,"report_month"?: string,"status"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_monthly_recaps_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_notification_outbox": {
                  Row: {
                    "accepted_at": string | null,"actor_id": string | null,"attempts": number,"available_at": string,"claim_token": string | null,"created_at": string,"event_key": string,"event_type": string,"first_attempt_at": string | null,"id": string,"last_error_code": string | null,"locked_until": string | null,"provider_message_id": string | null,"recap_id": string | null,"recipient_email": string | null,"recipient_id": string,"release_id": string | null,"request_body": string | null,"request_id": string | null,"request_status": string | null,"status": string,"update_id": string | null,"updated_at": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "accepted_at"?: string | null,"actor_id"?: string | null,"attempts"?: number,"available_at"?: string,"claim_token"?: string | null,"created_at"?: string,"event_key": string,"event_type": string,"first_attempt_at"?: string | null,"id"?: string,"last_error_code"?: string | null,"locked_until"?: string | null,"provider_message_id"?: string | null,"recap_id"?: string | null,"recipient_email"?: string | null,"recipient_id": string,"release_id"?: string | null,"request_body"?: string | null,"request_id"?: string | null,"request_status"?: string | null,"status"?: string,"update_id"?: string | null,"updated_at"?: string,"website_id": string
                  }
                  Update: {
                    "accepted_at"?: string | null,"actor_id"?: string | null,"attempts"?: number,"available_at"?: string,"claim_token"?: string | null,"created_at"?: string,"event_key"?: string,"event_type"?: string,"first_attempt_at"?: string | null,"id"?: string,"last_error_code"?: string | null,"locked_until"?: string | null,"provider_message_id"?: string | null,"recap_id"?: string | null,"recipient_email"?: string | null,"recipient_id"?: string,"release_id"?: string | null,"request_body"?: string | null,"request_id"?: string | null,"request_status"?: string | null,"status"?: string,"update_id"?: string | null,"updated_at"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_notification_outbox_recap_id_fkey"
      columns: ["recap_id"]
isOneToOne: false
      referencedRelation: "wm_monthly_recaps"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_notification_outbox_release_id_fkey"
      columns: ["release_id"]
isOneToOne: false
      referencedRelation: "wm_releases"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_notification_outbox_request_id_fkey"
      columns: ["request_id"]
isOneToOne: false
      referencedRelation: "wm_requests"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_notification_outbox_update_id_fkey"
      columns: ["update_id"]
isOneToOne: false
      referencedRelation: "wm_request_updates"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_notification_outbox_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_release_requests": {
                  Row: {
                    "linked_at": string,"linked_by": string | null,"release_id": string,"request_id": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "linked_at"?: string,"linked_by"?: string | null,"release_id": string,"request_id": string,"website_id": string
                  }
                  Update: {
                    "linked_at"?: string,"linked_by"?: string | null,"release_id"?: string,"request_id"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_release_requests_release_fkey"
      columns: ["release_id","website_id"]
isOneToOne: false
      referencedRelation: "wm_releases"
      referencedColumns: ["id","website_id"]
    },{
      foreignKeyName: "wm_release_requests_request_fkey"
      columns: ["request_id","website_id"]
isOneToOne: false
      referencedRelation: "wm_requests"
      referencedColumns: ["id","website_id"]
    }
                  ]
                },"wm_releases": {
                  Row: {
                    "client_visible": boolean,"created_at": string,"created_by": string | null,"id": string,"live_url": string,"published_at": string | null,"published_on": string | null,"screenshot_path": string | null,"source": string,"status": string,"summary": string,"title": string,"updated_at": string,"vercel_deployment_id": string | null,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_visible"?: boolean,"created_at"?: string,"created_by"?: string | null,"id"?: string,"live_url": string,"published_at"?: string | null,"published_on"?: string | null,"screenshot_path"?: string | null,"source"?: string,"status"?: string,"summary": string,"title": string,"updated_at"?: string,"vercel_deployment_id"?: string | null,"website_id": string
                  }
                  Update: {
                    "client_visible"?: boolean,"created_at"?: string,"created_by"?: string | null,"id"?: string,"live_url"?: string,"published_at"?: string | null,"published_on"?: string | null,"screenshot_path"?: string | null,"source"?: string,"status"?: string,"summary"?: string,"title"?: string,"updated_at"?: string,"vercel_deployment_id"?: string | null,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_releases_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_request_updates": {
                  Row: {
                    "author_id": string | null,"author_kind": string,"body": string,"created_at": string,"id": string,"request_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "author_id"?: string | null,"author_kind"?: string,"body": string,"created_at"?: string,"id"?: string,"request_id": string
                  }
                  Update: {
                    "author_id"?: string | null,"author_kind"?: string,"body"?: string,"created_at"?: string,"id"?: string,"request_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_request_updates_request_id_fkey"
      columns: ["request_id"]
isOneToOne: false
      referencedRelation: "wm_requests"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_requests": {
                  Row: {
                    "created_at": string,"deleted_at": string | null,"deleted_by": string | null,"description": string,"id": string,"kind": string,"page_url": string | null,"purge_started_at": string | null,"status": string,"submitted_by": string | null,"title": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"description": string,"id"?: string,"kind": string,"page_url"?: string | null,"purge_started_at"?: string | null,"status"?: string,"submitted_by"?: string | null,"title": string,"website_id": string
                  }
                  Update: {
                    "created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"description"?: string,"id"?: string,"kind"?: string,"page_url"?: string | null,"purge_started_at"?: string | null,"status"?: string,"submitted_by"?: string | null,"title"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_requests_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_stripe_billing_contacts": {
                  Row: {
                    "stripe_customer_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "stripe_customer_id": string,"user_id": string
                  }
                  Update: {
                    "stripe_customer_id"?: string,"user_id"?: string
                  }
                  Relationships: [

                  ]
                },"wm_stripe_checkout_attempts": {
                  Row: {
                    "billing_user_id": string,"created_at": string,"id": string,"request_body": string,"status": string,"stripe_livemode": boolean,"stripe_price_id": string,"stripe_session_id": string | null,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "billing_user_id": string,"created_at"?: string,"id": string,"request_body": string,"status"?: string,"stripe_livemode"?: boolean,"stripe_price_id": string,"stripe_session_id"?: string | null,"website_id": string
                  }
                  Update: {
                    "billing_user_id"?: string,"created_at"?: string,"id"?: string,"request_body"?: string,"status"?: string,"stripe_livemode"?: boolean,"stripe_price_id"?: string,"stripe_session_id"?: string | null,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_stripe_checkout_attempts_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_stripe_enrollment_approvals": {
                  Row: {
                    "approved": boolean,"approved_at": string | null,"approved_by": string | null,"billing_timezone": string,"billing_user_id": string | null,"created_at": string,"first_charge_at": string,"first_charge_on": string,"outside_paid_through": string | null,"previous_provider": string,"recurring_collection_stopped": boolean,"updated_at": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "approved"?: boolean,"approved_at"?: string | null,"approved_by"?: string | null,"billing_timezone": string,"billing_user_id"?: string | null,"created_at"?: string,"first_charge_at": string,"first_charge_on": string,"outside_paid_through"?: string | null,"previous_provider": string,"recurring_collection_stopped"?: boolean,"updated_at"?: string,"website_id": string
                  }
                  Update: {
                    "approved"?: boolean,"approved_at"?: string | null,"approved_by"?: string | null,"billing_timezone"?: string,"billing_user_id"?: string | null,"created_at"?: string,"first_charge_at"?: string,"first_charge_on"?: string,"outside_paid_through"?: string | null,"previous_provider"?: string,"recurring_collection_stopped"?: boolean,"updated_at"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_stripe_enrollment_approvals_website_id_fkey"
      columns: ["website_id"]
isOneToOne: true
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_stripe_invoice_events": {
                  Row: {
                    "received_at": string,"stripe_created_at": number,"stripe_event_id": string,"stripe_event_type": string,"stripe_invoice_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "received_at"?: string,"stripe_created_at": number,"stripe_event_id": string,"stripe_event_type": string,"stripe_invoice_id": string
                  }
                  Update: {
                    "received_at"?: string,"stripe_created_at"?: number,"stripe_event_id"?: string,"stripe_event_type"?: string,"stripe_invoice_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_stripe_invoice_events_stripe_invoice_id_fkey"
      columns: ["stripe_invoice_id"]
isOneToOne: false
      referencedRelation: "wm_stripe_invoices"
      referencedColumns: ["stripe_invoice_id"]
    }
                  ]
                },"wm_stripe_invoices": {
                  Row: {
                    "amount_due_cents": number,"amount_paid_cents": number,"amount_remaining_cents": number,"currency": string,"last_event_created": number,"last_synced_at": string,"paid_at": string | null,"service_period_end": string,"service_period_start": string,"status": string,"stripe_customer_id": string,"stripe_invoice_id": string,"stripe_livemode": boolean,"stripe_subscription_id": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_due_cents": number,"amount_paid_cents": number,"amount_remaining_cents": number,"currency": string,"last_event_created": number,"last_synced_at"?: string,"paid_at"?: string | null,"service_period_end": string,"service_period_start": string,"status": string,"stripe_customer_id": string,"stripe_invoice_id": string,"stripe_livemode": boolean,"stripe_subscription_id": string,"website_id": string
                  }
                  Update: {
                    "amount_due_cents"?: number,"amount_paid_cents"?: number,"amount_remaining_cents"?: number,"currency"?: string,"last_event_created"?: number,"last_synced_at"?: string,"paid_at"?: string | null,"service_period_end"?: string,"service_period_start"?: string,"status"?: string,"stripe_customer_id"?: string,"stripe_invoice_id"?: string,"stripe_livemode"?: boolean,"stripe_subscription_id"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_stripe_invoice_account_fkey"
      columns: ["website_id","stripe_livemode"]
isOneToOne: false
      referencedRelation: "wm_stripe_website_accounts"
      referencedColumns: ["website_id","stripe_livemode"]
    }
                  ]
                },"wm_stripe_subscription_events": {
                  Row: {
                    "received_at": string,"stripe_created_at": string,"stripe_customer_id": string,"stripe_event_id": string,"stripe_event_type": string,"stripe_livemode": boolean | null,"stripe_subscription_id": string,"subscription_status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "received_at"?: string,"stripe_created_at": string,"stripe_customer_id": string,"stripe_event_id": string,"stripe_event_type": string,"stripe_livemode"?: boolean | null,"stripe_subscription_id": string,"subscription_status": string
                  }
                  Update: {
                    "received_at"?: string,"stripe_created_at"?: string,"stripe_customer_id"?: string,"stripe_event_id"?: string,"stripe_event_type"?: string,"stripe_livemode"?: boolean | null,"stripe_subscription_id"?: string,"subscription_status"?: string
                  }
                  Relationships: [

                  ]
                },"wm_stripe_website_accounts": {
                  Row: {
                    "billing_user_id": string | null,"checkout_attempt_id": string,"linked_at": string,"stripe_customer_id": string,"stripe_livemode": boolean,"stripe_subscription_id": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "billing_user_id"?: string | null,"checkout_attempt_id": string,"linked_at"?: string,"stripe_customer_id": string,"stripe_livemode": boolean,"stripe_subscription_id": string,"website_id": string
                  }
                  Update: {
                    "billing_user_id"?: string | null,"checkout_attempt_id"?: string,"linked_at"?: string,"stripe_customer_id"?: string,"stripe_livemode"?: boolean,"stripe_subscription_id"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_stripe_website_accounts_checkout_attempt_id_fkey"
      columns: ["checkout_attempt_id"]
isOneToOne: true
      referencedRelation: "wm_stripe_checkout_attempts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wm_stripe_website_accounts_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_time_entries": {
                  Row: {
                    "id": string,"logged_by": string | null,"minutes": number,"request_id": string,"worked_on": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"logged_by"?: string | null,"minutes": number,"request_id": string,"worked_on": string
                  }
                  Update: {
                    "id"?: string,"logged_by"?: string | null,"minutes"?: number,"request_id"?: string,"worked_on"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_time_entries_request_id_fkey"
      columns: ["request_id"]
isOneToOne: false
      referencedRelation: "wm_requests"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_website_billing": {
                  Row: {
                    "linked_at": string,"stripe_subscription_id": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "linked_at"?: string,"stripe_subscription_id": string,"website_id": string
                  }
                  Update: {
                    "linked_at"?: string,"stripe_subscription_id"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_website_billing_website_id_fkey"
      columns: ["website_id"]
isOneToOne: true
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_website_members": {
                  Row: {
                    "user_id": string,"website_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "user_id": string,"website_id": string
                  }
                  Update: {
                    "user_id"?: string,"website_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_website_members_website_id_fkey"
      columns: ["website_id"]
isOneToOne: false
      referencedRelation: "wm_websites"
      referencedColumns: ["id"]
    }
                  ]
                },"wm_websites": {
                  Row: {
                    "id": string,"maintenance_plan": string | null,"monthly_allowance_minutes": number,"name": string,"organization_id": string,"site_url": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"maintenance_plan"?: string | null,"monthly_allowance_minutes": number,"name": string,"organization_id": string,"site_url": string
                  }
                  Update: {
                    "id"?: string,"maintenance_plan"?: string | null,"monthly_allowance_minutes"?: number,"name"?: string,"organization_id"?: string,"site_url"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wm_websites_organization_id_fkey"
      columns: ["organization_id"]
isOneToOne: false
      referencedRelation: "organizations"
      referencedColumns: ["id"]
    }
                  ]
                }
          
"commerce_checkout_reservations": {
                  Row: {
                    "amount_cents": number,"created_at": string,"currency": string,"environment": string,"id": string,"operation_key": string,"order_id": string,"organization_id": string,"provider": string,"provider_account_ref": string,"provider_session_ref": string | null,"retry_until": string,"status": string,"storefront_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents": number,"created_at"?: string,"currency"?: string,"environment"?: string,"id"?: string,"operation_key"?: string,"order_id": string,"organization_id": string,"provider"?: string,"provider_account_ref": string,"provider_session_ref"?: string | null,"retry_until"?: string,"status"?: string,"storefront_id": string,"updated_at"?: string
                  }
                  Update: {
                    "amount_cents"?: number,"created_at"?: string,"currency"?: string,"environment"?: string,"id"?: string,"operation_key"?: string,"order_id"?: string,"organization_id"?: string,"provider"?: string,"provider_account_ref"?: string,"provider_session_ref"?: string | null,"retry_until"?: string,"status"?: string,"storefront_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "commerce_checkout_order_fkey"
      columns: ["order_id","organization_id","storefront_id","currency","amount_cents"]
isOneToOne: false
      referencedRelation: "commerce_orders"
      referencedColumns: ["id","organization_id","storefront_id","currency","total_cents"]
    }
                  ]
                };
}
          Views: {
            [_ in never]: never
          }
          Functions: {
            "accept_current_legal_documents":
{ Args: { "p_privacy_version": string,"p_terms_version": string }; Returns: undefined
                           },
"accept_organization_invitation":
{ Args: { "p_invitation_id": string }; Returns: string
                           },
"associate_stripe_customer":
{ Args: { "customer_id": string,"org_id": string }; Returns: string
                           },
"begin_catalog_item_working_draft":
{ Args: { "p_item_id": string,"p_organization_id": string }; Returns: string
                           },
"catalog_working_draft_editor_action":
{ Args: { "p_action": string,"p_draft_id": string,"p_expected_revision": number,"p_item_id": string,"p_organization_id": string,"p_payload"?: Json }; Returns: Json
                           },
"claim_catalog_image_cleanup":
{ Args: { "p_limit"?: number }; Returns: {
              "lease_token": string,"object_path": string
            }[]
                           },
"complete_catalog_image_cleanup":
{ Args: { "p_lease_token": string,"p_paths": (string)[] }; Returns: number
                           },
"complete_stripe_checkout":
{ Args: { "p_customer_id": string,"p_plan_id": string,"p_price_id": string,"p_reservation_id": string,"p_session_id": string,"p_status": string,"p_subscription_id": string }; Returns: undefined
                           },
"complete_stripe_subscription_downgrade":
{ Args: { "p_change_id": string,"p_customer_id": string,"p_period_start": string,"p_price_id": string,"p_schedule_id": string,"p_subscription_id": string }; Returns: undefined
                           },
"complete_stripe_subscription_upgrade":
{ Args: { "p_change_id": string,"p_customer_id": string,"p_invoice_id": string,"p_price_id": string,"p_subscription_id": string }; Returns: undefined
                           },
"configure_organization_lead_form":
{ Args: { "p_enabled": boolean,"p_organization_id": string,"p_title": string }; Returns: string
                           },
"configure_website_lead_connection":
{ Args: { "p_api_key_hash": string,"p_enabled": boolean,"p_name": string,"p_organization_id": string }; Returns: string
                           },
"consume_catalog_website_request":
{ Args: { "p_api_key_hash": string }; Returns: {
              "allowed": boolean,"organization_id": string,"retry_after": number
            }[]
                           },
"consume_public_lead_attempt":
{ Args: { "p_form_id": string,"p_visitor_hash": string }; Returns: boolean
                           },
"convert_lead_to_customer":
{ Args: { "lead_uuid": string }; Returns: string
                           },
"crm_partner_blocks_paid_upgrade":
{ Args: { "org_uuid": string }; Returns: boolean
                           },
"create_catalog_template":
{ Args: { "p_description": string,"p_fields": Json,"p_kind": string,"p_name": string,"p_organization_id": string }; Returns: string
                           },
"create_estimate":
{ Args: { "p_customer_id": string,"p_items": Json,"p_notes": string,"p_organization_id": string }; Returns: string
                           },
"create_organization":
{ Args: { "org_name": string,"org_slug": string }; Returns: string
                           },
"create_organization_invitation":
{ Args: { "p_email": string,"p_organization_id": string,"p_role": string }; Returns: string
                           },
"create_platform_workspace":
{ Args: { "p_email": string,"p_name": string,"p_request_id": string,"p_slug": string,"p_timezone": string }; Returns: string
                           },
"delete_estimate":
{ Args: { "p_estimate_id": string,"p_organization_id": string }; Returns: undefined
                           },
"get_contact_import_capacity":
{ Args: { "p_organization_id": string,"p_resource": string }; Returns: {
              "is_unlimited": boolean,"remaining_count": number,"resource_limit": number,"used_count": number
            }[]
                           },
"get_estimate_customer_review":
{ Args: { "p_token_hash": string }; Returns: {
              "expires_at": string,"items": Json,"status": string,"workspace_name": string
            }[]
                           },
"get_estimate_review_response":
{ Args: { "p_estimate_id": string,"p_organization_id": string }; Returns: {
              "responded_at": string,"response": string
            }[]
                           },
"get_organization_subscription_access":
{ Args: { "org_uuid": string }; Returns: {
              "capacity_available": boolean,"catalog_image_slots": number,"catalog_items": number,"catalog_sections_per_item": number,"catalog_templates": number,"catalog_versions_per_template": number,"legacy_benefit_level": string,"managed_partner_access": boolean,"paid_upgrades_blocked": boolean
            }[]
                           },
"get_organization_subscription_usage":
{ Args: { "org_uuid": string }; Returns: {
              "plan_id": string,"plan_name": string,"resource": string,"resource_limit": number,"subscription_status": string,"used": number
            }[]
                           },
"get_platform_organization_details":
{ Args: { "org_uuid": string }; Returns: {
              "benefit_level": string,"maintenance_ends_at": string,"maintenance_starts_at": string,"organization_created_at": string,"organization_id": string,"organization_name": string,"organization_slug": string,"partner_granted_at": string,"plan_id": string,"plan_name": string,"subscription_status": string
            }[]
                           },
"get_platform_organizations":
{ Args: { "page_number"?: number,"page_size"?: number,"search_term"?: string }; Returns: {
              "benefit_level": string,"organization_created_at": string,"organization_id": string,"organization_name": string,"organization_slug": string,"plan_id": string,"plan_name": string,"subscription_status": string,"total_count": number
            }[]
                           },
"get_public_lead_form":
{ Args: { "p_form_id": string }; Returns: {
              "form_id": string,"title": string,"workspace_name": string
            }[]
                           },
"grant_crm_partner_access":
{ Args: { "agreement_ref": string,"ends_at": string | null,"grant_uuid": string,"org_uuid": string,"starts_at": string }; Returns: undefined
                           },
"grant_organization_partner":
{ Args: { "org_uuid": string }; Returns: undefined
                           },
"grant_platform_administrator":
{ Args: { "p_email": string }; Returns: string
                           },
"has_current_legal_acceptance":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"has_organization_crm_partner_access":
{ Args: { "org_uuid": string }; Returns: boolean
                           },
"import_catalog_draft":
{ Args: { "p_item": Json,"p_organization_id": string,"p_source": string,"p_template": Json }; Returns: string
                           },
"issue_estimate_review_link":
{ Args: { "p_estimate_id": string,"p_organization_id": string,"p_token_hash": string }; Returns: string
                           },
"list_platform_crm_partner_grants":
{ Args: { "org_uuid": string }; Returns: {
              "agreement_ref": string,"ends_at": string | null,"grant_id": string,"starts_at": string,"status": string
            }[]
                           },
"list_my_organization_invitations":
{ Args: Record<PropertyKey, never>; Returns: {
              "expires_at": string,"id": string,"organization_name": string,"organization_slug": string,"role": string
            }[]
                           },
"list_organization_invitations":
{ Args: { "p_organization_id": string }; Returns: {
              "created_at": string,"email": string,"expires_at": string,"id": string,"role": string,"status": string
            }[]
                           },
"list_platform_administrators":
{ Args: Record<PropertyKey, never>; Returns: {
              "created_at": string,"email": string,"role": string,"user_id": string
            }[]
                           },
"list_website_lead_connections":
{ Args: { "p_organization_id": string }; Returns: {
              "enabled": boolean,"id": string,"name": string
            }[]
                           },
"onboard_organization":
{ Args: { "p_address": string,"p_email": string,"p_name": string,"p_phone": string,"p_slug": string,"p_timezone": string,"p_website": string }; Returns: string
                           },
"publish_catalog_item_working_draft":
{ Args: { "p_expected_revision": number,"p_item_id": string,"p_organization_id": string }; Returns: string
                           },
"release_catalog_working_draft_image":
{ Args: { "p_expected_revision": number,"p_image_id": string,"p_item_id": string,"p_organization_id": string }; Returns: boolean
                           },
"remove_organization_member":
{ Args: { "p_member_id": string,"p_organization_id": string }; Returns: undefined
                           },
"reserve_catalog_working_draft_image":
{ Args: { "p_expected_revision": number,"p_file_extension": string,"p_item_id": string,"p_organization_id": string }; Returns: {
              "id": string,"object_path": string
            }[]
                           },
"respond_to_estimate_review":
{ Args: { "p_response": string,"p_token_hash": string }; Returns: string
                           },
"revoke_estimate_review_link":
{ Args: { "p_estimate_id": string,"p_organization_id": string }; Returns: boolean
                           },
"revoke_organization_invitation":
{ Args: { "p_invitation_id": string,"p_organization_id": string }; Returns: undefined
                           },
"revoke_crm_partner_access":
{ Args: { "grant_uuid": string,"org_uuid": string }; Returns: undefined
                           },
"revoke_organization_partner":
{ Args: { "org_uuid": string }; Returns: undefined
                           },
"revoke_platform_administrator":
{ Args: { "p_user_id": string }; Returns: boolean
                           },
"save_catalog_item_sections":
{ Args: { "p_expected_updated_at": string,"p_item_id": string,"p_organization_id": string,"p_sections": Json }; Returns: undefined
                           },
"save_catalog_item_working_draft":
{ Args: { "p_expected_revision": number,"p_item_data": Json,"p_item_id": string,"p_organization_id": string,"p_sections": Json }; Returns: number
                           },
"save_catalog_working_draft_gallery":
{ Args: { "p_expected_revision": number,"p_images": Json,"p_item_id": string,"p_organization_id": string }; Returns: number
                           },
"save_complete_catalog_working_draft":
{ Args: { "p_expected_revision": number,"p_images": Json,"p_item_data": Json,"p_item_id": string,"p_organization_id": string,"p_sections": Json }; Returns: number
                           },
"set_catalog_primary_image":
{ Args: { "p_image_id": string,"p_item_id": string,"p_organization_id": string }; Returns: undefined
                           },
"set_job_progress":
{ Args: { "p_expected_status": string,"p_job_id": string,"p_organization_id": string,"p_status": string }; Returns: undefined
                           },
"set_organization_maintenance":
{ Args: { "ends_at": string,"org_uuid": string,"starts_at": string }; Returns: undefined
                           },
"set_website_lead_connection_enabled":
{ Args: { "p_connection_id": string,"p_enabled": boolean,"p_organization_id": string }; Returns: undefined
                           },
"submit_public_lead":
{ Args: { "p_email": string,"p_form_id": string,"p_message": string,"p_name": string,"p_phone": string,"p_submission_id": string }; Returns: undefined
                           },
"submit_website_lead":
{ Args: { "p_api_key_hash": string,"p_email": string,"p_message": string,"p_name": string,"p_phone": string,"p_submission_id": string }; Returns: undefined
                           },
"sync_stripe_subscription":
{ Args: { "p_customer_id": string,"p_plan_id": string,"p_price_id": string,"p_status": string,"p_subscription_id": string }; Returns: undefined
                           },
"update_account_details":
{ Args: { "p_first_name": string,"p_last_name": string,"p_phone": string }; Returns: undefined
                           },
"update_catalog_template":
{ Args: { "p_description": string,"p_expected_version_id": string,"p_fields": Json,"p_name": string,"p_organization_id": string,"p_template_id": string }; Returns: string
                           },
"update_estimate_items":
{ Args: { "p_estimate_id": string,"p_items": Json,"p_organization_id": string }; Returns: undefined
                           },
"update_organization_member":
{ Args: { "p_member_id": string,"p_organization_id": string,"p_role": string,"p_status": string }; Returns: undefined
                           },
"wm_auto_publish_monthly_recaps":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"wm_bind_stripe_checkout":
{ Args: { "p_attempt_id": string,"p_customer_id": string,"p_livemode": boolean,"p_session_id": string,"p_subscription_id": string }; Returns: string
                           },
"wm_change_request_status":
{ Args: { "p_expected_status": string,"p_request_id": string,"p_status": string }; Returns: Json
                           },
"wm_claim_release_notifications":
{ Args: { "p_limit"?: number }; Returns: {
              "accepted_at": string | null,
"actor_id": string | null,
"attempts": number,
"available_at": string,
"claim_token": string | null,
"created_at": string,
"event_key": string,
"event_type": string,
"first_attempt_at": string | null,
"id": string,
"last_error_code": string | null,
"locked_until": string | null,
"provider_message_id": string | null,
"recap_id": string | null,
"recipient_email": string | null,
"recipient_id": string,
"release_id": string | null,
"request_body": string | null,
"request_id": string | null,
"request_status": string | null,
"status": string,
"update_id": string | null,
"updated_at": string,
"website_id": string
            }[]
                          SetofOptions: {
        from: "*"
        to: "wm_notification_outbox"
        isOneToOne: false
        isSetofReturn: true
      } },
"wm_claim_release_notifications_scoped":
{ Args: { "p_limit"?: number,"p_release_id"?: string }; Returns: {
              "accepted_at": string | null,
"actor_id": string | null,
"attempts": number,
"available_at": string,
"claim_token": string | null,
"created_at": string,
"event_key": string,
"event_type": string,
"first_attempt_at": string | null,
"id": string,
"last_error_code": string | null,
"locked_until": string | null,
"provider_message_id": string | null,
"recap_id": string | null,
"recipient_email": string | null,
"recipient_id": string,
"release_id": string | null,
"request_body": string | null,
"request_id": string | null,
"request_status": string | null,
"status": string,
"update_id": string | null,
"updated_at": string,
"website_id": string
            }[]
                          SetofOptions: {
        from: "*"
        to: "wm_notification_outbox"
        isOneToOne: false
        isSetofReturn: true
      } },
"wm_complete_request_with_release":
{ Args: { "p_expected_status": string,"p_release_id": string,"p_request_id": string }; Returns: Json
                           },
"wm_generate_external_billing_periods":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"wm_generate_maintenance_month":
{ Args: { "p_month"?: string }; Returns: number
                           },
"wm_generate_monthly_recaps":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"wm_maintenance_billing_calendar":
{ Args: Record<PropertyKey, never>; Returns: {
              "next_billing_on": string,"website_id": string
            }[]
                           },
"wm_managed_website_ids":
{ Args: Record<PropertyKey, never>; Returns: {
              "website_id": string
            }[]
                           },
"wm_monthly_usage":
{ Args: Record<PropertyKey, never>; Returns: {
              "allowance_minutes": number,"used_minutes": number,"website_id": string,"website_name": string
            }[]
                           },
"wm_owned_website_ids":
{ Args: Record<PropertyKey, never>; Returns: {
              "website_id": string
            }[]
                           },
"wm_post_request_message":
{ Args: { "p_body": string,"p_message_id": string,"p_request_id": string }; Returns: Json
                           },
"wm_prepare_maintenance_billing_period":
{ Args: { "p_amount_due_cents"?: number,"p_month": string,"p_website_id": string }; Returns: string
                           },
"wm_prepare_monthly_recap":
{ Args: { "p_month": string,"p_website_id": string }; Returns: string
                           },
"wm_publish_monthly_recap":
{ Args: { "p_recap_id": string }; Returns: string
                           },
"wm_record_maintenance_payment":
{ Args: { "p_amount_cents": number,"p_billing_period_id": string,"p_kind": string,"p_paid_on": string,"p_payment_id": string,"p_reference": string,"p_source": string }; Returns: string
                           },
"wm_remove_own_website_access":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"wm_request_action":
{ Args: { "p_action": string,"p_description"?: string,"p_kind"?: string,"p_page_url"?: string,"p_request_id": string,"p_title"?: string }; Returns: Json
                           },
"wm_reserve_approved_checkout":
{ Args: { "p_amount_cents": number,"p_approval_version": string,"p_currency": string,"p_id": string,"p_livemode": boolean,"p_price_id": string,"p_request_body": string,"p_user_id": string,"p_website_id": string }; Returns: Json
                           },
"wm_reserve_test_checkout":
{ Args: { "p_id": string,"p_price_id": string,"p_request_body": string,"p_user_id": string,"p_website_id": string }; Returns: Json
                           },
"wm_save_maintenance_plan":
{ Args: { "p_agreement_terms": string,"p_expected_updated_at"?: string,"p_monthly_amount_cents": number,"p_name": string,"p_starts_on": string,"p_status": string,"p_website_id": string }; Returns: Json
                           },
"wm_save_maintenance_template":
{ Args: { "p_category": string,"p_client_visible": boolean,"p_description": string,"p_expected_updated_at"?: string,"p_id": string,"p_include_current_month": boolean,"p_paused": boolean,"p_title": string,"p_website_id": string }; Returns: Json
                           },
"wm_save_stripe_enrollment_approval":
{ Args: { "p_approved": boolean,"p_billing_user_id": string,"p_expected_updated_at"?: string,"p_first_charge_on": string,"p_outside_paid_through": string,"p_previous_provider": string,"p_recurring_collection_stopped": boolean,"p_website_id": string }; Returns: Json
                           },
"wm_submit_request":
{ Args: { "p_description": string,"p_kind": string,"p_page_url": string,"p_request_id": string,"p_title": string,"p_website_id": string }; Returns: Json
                           },
"wm_sync_stripe_invoice":
{ Args: { "p_event_created": number,"p_event_id": string,"p_event_type": string,"p_invoice": Json }; Returns: boolean
                           },
"wm_void_maintenance_payment":
{ Args: { "p_payment_id": string,"p_reason": string }; Returns: string
                           },
"wm_website_billing_candidates":
{ Args: { "p_website_id": string }; Returns: {
              "display_name": string,"email": string,"user_id": string
            }[]
                           }
          
"commerce_consume_checkout_attempt":
{ Args: { "p_organization_id": string,"p_storefront_id": string }; Returns: boolean };
"commerce_confirm_stripe_payment": {
Args: {
p_organization_id: string;
p_order_id: string;
p_operation_key: string;
p_account_ref: string;
p_session_ref: string;
p_payment_ref: string;
p_event_ref: string;
p_payload_sha256: string;
p_amount_cents: number;
};
Returns: Json;
};
"commerce_record_printify_settlement": { Args: {
  p_fulfillment_id: string; p_organization_id: string; p_shop_ref: string; p_order_ref: string;
  p_cents: number; p_data: Json;
}; Returns: undefined };
"commerce_record_stripe_settlement": { Args: {
  p_organization_id: string; p_order_id: string; p_account_ref: string; p_payment_ref: string;
  p_kind: string; p_reference: string; p_cents: number; p_occurred_at: string;
}; Returns: undefined };
"commerce_fulfillment_action": { Args: { p_slug: string; p_id: string; p_action: string; p_data: Json }; Returns: Json };
"commerce_destination_rates": { Args: { p_slug: string; p_data: Json }; Returns: Json };
"commerce_physical_checkout": { Args: {
  p_organization_id: string; p_storefront_id: string; p_variant_id: string; p_quantity: number;
  p_customer_email: string; p_idempotency_key: string; p_provider_account_ref: string; p_data: Json;
}; Returns: Json };
"commerce_expire_stripe_checkout": {
Args: {
p_organization_id: string;
p_order_id: string;
p_operation_key: string;
p_account_ref: string;
p_session_ref: string;
p_event_ref: string;
p_payload_sha256: string;
p_amount_cents: number;
};
Returns: Json;
};
"commerce_get_download_asset":
{ Args: { "p_organization_id": string,"p_storefront_id": string,"p_order_id": string,"p_entitlement_id": string }; Returns: Json };
"commerce_manage_website_connection": { Args: {p_slug: string; p_action: string; p_data: Json}; Returns: Json };
"commerce_resolve_website_checkout": { Args: {p_key_hash: string; p_variant_id: string}; Returns: Json };
"commerce_read_products":
{ Args: { p_key_hash: string; p_slug: string | null; p_offset: number }; Returns: Json };
"commerce_read_perks": { Args: { p_key_hash: string }; Returns: Json };
"consumer_downloads": { Args: { p_order: string }; Returns: Json };
"financial_record": { Args: { p_slug: string; p_data: Json }; Returns: undefined };
"financial_report": { Args: { p_slug: string; p_start: string; p_end: string }; Returns: Json };
"reward_admin": { Args: { p_slug: string; p_action: string; p_data: Json }; Returns: Json };
"consumer_discover_perks": { Args: { p_after?: string }; Returns: Json };
"consumer_portal": { Args: { p_action: string; p_data: Json }; Returns: Json };
"commercial_previews": { Args: { p_slug: string }; Returns: Json };
"commercial_shipping": { Args: { p_slug: string; p_item: string; p_state: string; p_carrier: string; p_tracking: string }; Returns: undefined };
"commercial_store": { Args: { p_slug: string }; Returns: Json };
"commercial_edit": { Args: { p_slug: string; p_action: string; p_data: Json }; Returns: undefined };
"commerce_get_dashboard":
{ Args: { "p_slug": string }; Returns: Json };
"commerce_update_draft_price":
{ Args: { "p_slug": string,"p_variant_id": string,"p_price_cents": number }; Returns: boolean };
"commerce_claim_checkout":
{ Args: { "p_organization_id": string,"p_provider_account_ref": string,"p_reservation_id": string,"p_storefront_id": string }; Returns: Json
                           };
"commerce_prepare_checkout":
{ Args: { "p_customer_email": string,"p_idempotency_key": string,"p_organization_id": string,"p_provider_account_ref": string,"p_quantity": number,"p_storefront_id": string,"p_variant_id": string }; Returns: Json
                           };
"commerce_record_checkout_session":
{ Args: { "p_operation_key": string,"p_organization_id": string,"p_provider_account_ref": string,"p_provider_session_ref": string,"p_reservation_id": string,"p_storefront_id": string }; Returns: Json
                           };
}
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {

          }
        },"public": {
          Enums: {

          }
        }
} as const
