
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
                    "alt_text": string,"created_at": string,"file_extension": string,"id": string,"item_id": string,"object_path": string | null,"organization_id": string,"position": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "alt_text"?: string,"created_at"?: string,"file_extension": string,"id"?: string,"item_id": string,"object_path"?: never,"organization_id": string,"position"?: number,"updated_at"?: string
                  }
                  Update: {
                    "alt_text"?: string,"created_at"?: string,"file_extension"?: string,"id"?: string,"item_id"?: string,"object_path"?: never,"organization_id"?: string,"position"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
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
                }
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
"complete_stripe_subscription_upgrade":
{ Args: { "p_change_id": string,"p_customer_id": string,"p_invoice_id": string,"p_price_id": string,"p_subscription_id": string }; Returns: undefined
                           },
"configure_organization_lead_form":
{ Args: { "p_enabled": boolean,"p_organization_id": string,"p_title": string }; Returns: string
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
"grant_organization_partner":
{ Args: { "org_uuid": string }; Returns: undefined
                           },
"grant_platform_administrator":
{ Args: { "p_email": string }; Returns: string
                           },
"has_current_legal_acceptance":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"issue_estimate_review_link":
{ Args: { "p_estimate_id": string,"p_organization_id": string,"p_token_hash": string }; Returns: string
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
"onboard_organization":
{ Args: { "p_address": string,"p_email": string,"p_name": string,"p_phone": string,"p_slug": string,"p_timezone": string,"p_website": string }; Returns: string
                           },
"remove_organization_member":
{ Args: { "p_member_id": string,"p_organization_id": string }; Returns: undefined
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
"revoke_organization_partner":
{ Args: { "org_uuid": string }; Returns: undefined
                           },
"revoke_platform_administrator":
{ Args: { "p_user_id": string }; Returns: boolean
                           },
"save_catalog_item_sections":
{ Args: { "p_expected_updated_at": string,"p_item_id": string,"p_organization_id": string,"p_sections": Json }; Returns: undefined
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
"submit_public_lead":
{ Args: { "p_email": string,"p_form_id": string,"p_message": string,"p_name": string,"p_phone": string,"p_submission_id": string }; Returns: undefined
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
                           }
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
