export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

export type Database = {
  graphql_public: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      graphql: {
        Args: { extensions?: Json; operationName?: string; query?: string; variables?: Json };
        Returns: Json;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  public: {
    Tables: {
      approvals: {
        Row: {
          approver_id: string | null;
          decided_at: string;
          decision: string;
          for_person_id: string | null;
          id: number;
          proposal_id: string;
          reason: string | null;
        };
        ComputedFields: never;
        Insert: {
          approver_id?: string | null;
          decided_at?: string;
          decision: string;
          for_person_id?: string | null;
          id?: never;
          proposal_id: string;
          reason?: string | null;
        };
        Update: {
          approver_id?: string | null;
          decided_at?: string;
          decision?: string;
          for_person_id?: string | null;
          id?: never;
          proposal_id?: string;
          reason?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "approvals_for_person_id_fkey";
            columns: ["for_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "approvals_proposal_id_fkey";
            columns: ["proposal_id"];
            isOneToOne: false;
            referencedRelation: "proposals";
            referencedColumns: ["id"];
          },
        ];
      };
      audit_log: {
        Row: {
          action: string;
          actor_id: string | null;
          at: string;
          id: number;
          space_id: string | null;
          target: NonNullable<Json>;
        };
        ComputedFields: never;
        Insert: {
          action: string;
          actor_id?: string | null;
          at?: string;
          id?: never;
          space_id?: string | null;
          target?: NonNullable<Json>;
        };
        Update: {
          action?: string;
          actor_id?: string | null;
          at?: string;
          id?: never;
          space_id?: string | null;
          target?: NonNullable<Json>;
        };
        Relationships: [
          {
            foreignKeyName: "audit_log_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
        ];
      };
      consents: {
        Row: {
          given_at: string;
          id: string;
          kind: Database["public"]["Enums"]["consent_kind"];
          user_id: string;
          withdrawn_at: string | null;
          wording_version: string;
        };
        ComputedFields: never;
        Insert: {
          given_at?: string;
          id?: string;
          kind: Database["public"]["Enums"]["consent_kind"];
          user_id: string;
          withdrawn_at?: string | null;
          wording_version: string;
        };
        Update: {
          given_at?: string;
          id?: string;
          kind?: Database["public"]["Enums"]["consent_kind"];
          user_id?: string;
          withdrawn_at?: string | null;
          wording_version?: string;
        };
        Relationships: [];
      };
      detached_records: {
        Row: {
          detached_at: string;
          person_id: string;
          proposal_id: string | null;
          space_id: string;
        };
        ComputedFields: never;
        Insert: {
          detached_at?: string;
          person_id: string;
          proposal_id?: string | null;
          space_id: string;
        };
        Update: {
          detached_at?: string;
          person_id?: string;
          proposal_id?: string | null;
          space_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "detached_records_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "detached_records_proposal_id_fkey";
            columns: ["proposal_id"];
            isOneToOne: false;
            referencedRelation: "proposals";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "detached_records_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
        ];
      };
      family_spaces: {
        Row: {
          anchor_partner_id: string | null;
          anchor_person_id: string;
          created_at: string;
          id: string;
          name: string;
          owner_user_id: string;
        };
        ComputedFields: never;
        Insert: {
          anchor_partner_id?: string | null;
          anchor_person_id: string;
          created_at?: string;
          id?: string;
          name: string;
          owner_user_id: string;
        };
        Update: {
          anchor_partner_id?: string | null;
          anchor_person_id?: string;
          created_at?: string;
          id?: string;
          name?: string;
          owner_user_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "family_spaces_anchor_partner_id_fkey";
            columns: ["anchor_partner_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "family_spaces_anchor_person_id_fkey";
            columns: ["anchor_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
        ];
      };
      invites: {
        Row: {
          accepted_at: string | null;
          accepted_by: string | null;
          created_at: string;
          expires_at: string;
          id: string;
          invited_by: string | null;
          person_id: string | null;
          phone_hash: string;
          role: Database["public"]["Enums"]["member_role"];
          space_id: string;
          status: Database["public"]["Enums"]["invite_status"];
          token_hash: string;
        };
        ComputedFields: never;
        Insert: {
          accepted_at?: string | null;
          accepted_by?: string | null;
          created_at?: string;
          expires_at?: string;
          id?: string;
          invited_by?: string | null;
          person_id?: string | null;
          phone_hash: string;
          role: Database["public"]["Enums"]["member_role"];
          space_id: string;
          status?: Database["public"]["Enums"]["invite_status"];
          token_hash: string;
        };
        Update: {
          accepted_at?: string | null;
          accepted_by?: string | null;
          created_at?: string;
          expires_at?: string;
          id?: string;
          invited_by?: string | null;
          person_id?: string | null;
          phone_hash?: string;
          role?: Database["public"]["Enums"]["member_role"];
          space_id?: string;
          status?: Database["public"]["Enums"]["invite_status"];
          token_hash?: string;
        };
        Relationships: [
          {
            foreignKeyName: "invites_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "invites_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
        ];
      };
      memberships: {
        Row: {
          confirmed_at: string;
          invited_by: string | null;
          person_id: string | null;
          role: Database["public"]["Enums"]["member_role"];
          space_id: string;
          status: Database["public"]["Enums"]["membership_status"];
          user_id: string;
        };
        ComputedFields: never;
        Insert: {
          confirmed_at?: string;
          invited_by?: string | null;
          person_id?: string | null;
          role: Database["public"]["Enums"]["member_role"];
          space_id: string;
          status?: Database["public"]["Enums"]["membership_status"];
          user_id: string;
        };
        Update: {
          confirmed_at?: string;
          invited_by?: string | null;
          person_id?: string | null;
          role?: Database["public"]["Enums"]["member_role"];
          space_id?: string;
          status?: Database["public"]["Enums"]["membership_status"];
          user_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "memberships_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "memberships_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
        ];
      };
      persons: {
        Row: {
          birth_date: string | null;
          birth_date_precision: Database["public"]["Enums"]["date_precision"] | null;
          created_at: string;
          created_by: string | null;
          death_date: string | null;
          death_date_precision: Database["public"]["Enums"]["date_precision"] | null;
          family_name: string | null;
          gender: Database["public"]["Enums"]["person_gender"] | null;
          given_names: string;
          guardian_person_id: string | null;
          id: string;
          is_deceased: boolean;
          name_hidden: boolean;
          updated_at: string;
          user_id: string | null;
          person_is_living: boolean | null;
        };
        ComputedFields: "person_is_living";
        Insert: {
          birth_date?: string | null;
          birth_date_precision?: Database["public"]["Enums"]["date_precision"] | null;
          created_at?: string;
          created_by?: string | null;
          death_date?: string | null;
          death_date_precision?: Database["public"]["Enums"]["date_precision"] | null;
          family_name?: string | null;
          gender?: Database["public"]["Enums"]["person_gender"] | null;
          given_names: string;
          guardian_person_id?: string | null;
          id?: string;
          is_deceased?: boolean;
          name_hidden?: boolean;
          updated_at?: string;
          user_id?: string | null;
        };
        Update: {
          birth_date?: string | null;
          birth_date_precision?: Database["public"]["Enums"]["date_precision"] | null;
          created_at?: string;
          created_by?: string | null;
          death_date?: string | null;
          death_date_precision?: Database["public"]["Enums"]["date_precision"] | null;
          family_name?: string | null;
          gender?: Database["public"]["Enums"]["person_gender"] | null;
          given_names?: string;
          guardian_person_id?: string | null;
          id?: string;
          is_deceased?: boolean;
          name_hidden?: boolean;
          updated_at?: string;
          user_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "persons_guardian_person_id_fkey";
            columns: ["guardian_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
        ];
      };
      proposals: {
        Row: {
          applied_person_id: string | null;
          created_at: string;
          decided_at: string | null;
          from_guest: boolean;
          id: string;
          kind: Database["public"]["Enums"]["proposal_kind"];
          paused_link: boolean;
          payload: NonNullable<Json>;
          proposed_by: string | null;
          space_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
          target_relationship_id: string | null;
          witness_person_ids: string[];
        };
        ComputedFields: never;
        Insert: {
          applied_person_id?: string | null;
          created_at?: string;
          decided_at?: string | null;
          from_guest?: boolean;
          id?: string;
          kind: Database["public"]["Enums"]["proposal_kind"];
          paused_link?: boolean;
          payload: NonNullable<Json>;
          proposed_by?: string | null;
          space_id: string;
          status?: Database["public"]["Enums"]["proposal_status"];
          target_relationship_id?: string | null;
          witness_person_ids?: string[];
        };
        Update: {
          applied_person_id?: string | null;
          created_at?: string;
          decided_at?: string | null;
          from_guest?: boolean;
          id?: string;
          kind?: Database["public"]["Enums"]["proposal_kind"];
          paused_link?: boolean;
          payload?: NonNullable<Json>;
          proposed_by?: string | null;
          space_id?: string;
          status?: Database["public"]["Enums"]["proposal_status"];
          target_relationship_id?: string | null;
          witness_person_ids?: string[];
        };
        Relationships: [
          {
            foreignKeyName: "proposals_applied_person_id_fkey";
            columns: ["applied_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "proposals_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "proposals_target_relationship_id_fkey";
            columns: ["target_relationship_id"];
            isOneToOne: false;
            referencedRelation: "relationships";
            referencedColumns: ["id"];
          },
        ];
      };
      relationships: {
        Row: {
          claimed_by: string | null;
          confirmed_by: string | null;
          created_at: string;
          end_date: string | null;
          from_person_id: string;
          id: string;
          kind: Database["public"]["Enums"]["relationship_kind"];
          start_date: string | null;
          status: Database["public"]["Enums"]["edge_status"];
          subtype: Database["public"]["Enums"]["relationship_subtype"];
          subtype_private: boolean;
          superseded_at: string | null;
          superseded_by_proposal: string | null;
          to_person_id: string;
        };
        ComputedFields: never;
        Insert: {
          claimed_by?: string | null;
          confirmed_by?: string | null;
          created_at?: string;
          end_date?: string | null;
          from_person_id: string;
          id?: string;
          kind: Database["public"]["Enums"]["relationship_kind"];
          start_date?: string | null;
          status?: Database["public"]["Enums"]["edge_status"];
          subtype: Database["public"]["Enums"]["relationship_subtype"];
          subtype_private?: boolean;
          superseded_at?: string | null;
          superseded_by_proposal?: string | null;
          to_person_id: string;
        };
        Update: {
          claimed_by?: string | null;
          confirmed_by?: string | null;
          created_at?: string;
          end_date?: string | null;
          from_person_id?: string;
          id?: string;
          kind?: Database["public"]["Enums"]["relationship_kind"];
          start_date?: string | null;
          status?: Database["public"]["Enums"]["edge_status"];
          subtype?: Database["public"]["Enums"]["relationship_subtype"];
          subtype_private?: boolean;
          superseded_at?: string | null;
          superseded_by_proposal?: string | null;
          to_person_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "relationships_from_person_id_fkey";
            columns: ["from_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "relationships_superseded_by_proposal_fkey";
            columns: ["superseded_by_proposal"];
            isOneToOne: false;
            referencedRelation: "proposals";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "relationships_to_person_id_fkey";
            columns: ["to_person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
        ];
      };
      space_admins: {
        Row: {
          granted_at: string;
          granted_by: string | null;
          scope: Database["public"]["Enums"]["admin_scope"];
          space_id: string;
          user_id: string;
        };
        ComputedFields: never;
        Insert: {
          granted_at?: string;
          granted_by?: string | null;
          scope: Database["public"]["Enums"]["admin_scope"];
          space_id: string;
          user_id: string;
        };
        Update: {
          granted_at?: string;
          granted_by?: string | null;
          scope?: Database["public"]["Enums"]["admin_scope"];
          space_id?: string;
          user_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "space_admins_space_id_fkey";
            columns: ["space_id"];
            isOneToOne: false;
            referencedRelation: "family_spaces";
            referencedColumns: ["id"];
          },
        ];
      };
      stewardships: {
        Row: {
          granted_at: string;
          granted_by: string | null;
          person_id: string;
          steward_user_id: string;
        };
        ComputedFields: never;
        Insert: {
          granted_at?: string;
          granted_by?: string | null;
          person_id: string;
          steward_user_id: string;
        };
        Update: {
          granted_at?: string;
          granted_by?: string | null;
          person_id?: string;
          steward_user_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "stewardships_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "persons";
            referencedColumns: ["id"];
          },
        ];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      accept_invite: { Args: { p_token: string }; Returns: string };
      audit_entries: {
        Args: { p_limit?: number; p_space: string };
        Returns: {
          action: string;
          actor_id: string;
          at: string;
          target: Json;
        }[];
      };
      create_family_space: {
        Args: {
          p_birth_date?: string;
          p_birth_date_precision?: Database["public"]["Enums"]["date_precision"];
          p_family_name?: string;
          p_given_names: string;
          p_name: string;
        };
        Returns: string;
      };
      create_invite: {
        Args: { p_person?: string; p_phone: string; p_space: string };
        Returns: string;
      };
      decide_proposal: {
        Args: { p_decision: string; p_proposal: string; p_reason?: string };
        Returns: Database["public"]["Enums"]["proposal_status"];
      };
      decline_invite: { Args: { p_token: string }; Returns: undefined };
      detached_people: {
        Args: { p_space: string };
        Returns: {
          detached_at: string;
          family_name: string;
          given_names: string;
          id: string;
          is_living: boolean;
        }[];
      };
      erase_my_record: { Args: Record<PropertyKey, never>; Returns: undefined };
      give_consent: {
        Args: { p_kind: Database["public"]["Enums"]["consent_kind"]; p_wording_version: string };
        Returns: undefined;
      };
      grant_stewardship: {
        Args: { p_person: string; p_space: string; p_user: string };
        Returns: undefined;
      };
      invite_preview: {
        Args: { p_token: string };
        Returns: {
          expired: boolean;
          person_given_names: string;
          role: Database["public"]["Enums"]["member_role"];
          space_name: string;
        }[];
      };
      leave_space: { Args: { p_space: string }; Returns: undefined };
      my_consents: {
        Args: Record<PropertyKey, never>;
        Returns: {
          given_at: string;
          kind: Database["public"]["Enums"]["consent_kind"];
          wording_version: string;
        }[];
      };
      my_proposals: {
        Args: { p_space: string };
        Returns: {
          created_at: string;
          decided_at: string;
          kind: Database["public"]["Enums"]["proposal_kind"];
          payload: Json;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      my_spaces: {
        Args: Record<PropertyKey, never>;
        Returns: {
          can_approve_guests: boolean;
          is_admin: boolean;
          name: string;
          person_id: string;
          role: Database["public"]["Enums"]["member_role"];
          space_id: string;
        }[];
      };
      pending_approvals: {
        Args: { p_space: string };
        Returns: {
          created_at: string;
          from_guest: boolean;
          kind: Database["public"]["Enums"]["proposal_kind"];
          payload: Json;
          proposal_id: string;
          proposed_by: string;
        }[];
      };
      person_is_living: {
        Args: {
          p: Omit<
            Database["public"]["Tables"]["persons"]["Row"],
            Database["public"]["Tables"]["persons"]["ComputedFields"]
          >;
        };
        Returns: boolean;
      };
      propose_erase_person: {
        Args: { p_person: string; p_reason: string; p_space: string };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_person: {
        Args: {
          p_birth_date?: string;
          p_birth_date_precision?: Database["public"]["Enums"]["date_precision"];
          p_death_date?: string;
          p_death_date_precision?: Database["public"]["Enums"]["date_precision"];
          p_family_name?: string;
          p_gender?: Database["public"]["Enums"]["person_gender"];
          p_given_names: string;
          p_is_deceased?: boolean;
          p_link_person: string;
          p_relation: string;
          p_space: string;
          p_subtype: Database["public"]["Enums"]["relationship_subtype"];
          p_subtype_private?: boolean;
        };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_person_update: {
        Args: { p_changes: Json; p_person: string; p_space: string };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_reattach: {
        Args: {
          p_link_person: string;
          p_person: string;
          p_relation: string;
          p_space: string;
          p_subtype: Database["public"]["Enums"]["relationship_subtype"];
        };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_relationship: {
        Args: {
          p_end_date?: string;
          p_from_person: string;
          p_kind: Database["public"]["Enums"]["relationship_kind"];
          p_space: string;
          p_start_date?: string;
          p_subtype: Database["public"]["Enums"]["relationship_subtype"];
          p_subtype_private?: boolean;
          p_to_person: string;
        };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_relationship_correction: {
        Args: {
          p_action: string;
          p_end_date?: string;
          p_from_person?: string;
          p_kind?: Database["public"]["Enums"]["relationship_kind"];
          p_reason: string;
          p_relationship: string;
          p_space: string;
          p_start_date?: string;
          p_subtype?: Database["public"]["Enums"]["relationship_subtype"];
          p_subtype_private?: boolean;
          p_to_person?: string;
        };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      propose_sibling: {
        Args: {
          p_anchor: string;
          p_birth_date?: string;
          p_death_date?: string;
          p_family_name?: string;
          p_gender?: Database["public"]["Enums"]["person_gender"];
          p_given_names: string;
          p_half_via_parent?: string;
          p_is_deceased?: boolean;
          p_space: string;
        };
        Returns: {
          person_id: string;
          proposal_id: string;
          status: Database["public"]["Enums"]["proposal_status"];
        }[];
      };
      remove_member: {
        Args: { p_reason: string; p_space: string; p_user: string };
        Returns: undefined;
      };
      removed_members: {
        Args: { p_space: string };
        Returns: {
          display_name: string;
          user_id: string;
        }[];
      };
      restore_member: { Args: { p_space: string; p_user: string }; Returns: undefined };
      set_guest_approver: {
        Args: { p_allowed: boolean; p_space: string; p_user: string };
        Returns: undefined;
      };
      space_members: {
        Args: { p_space: string };
        Returns: {
          can_approve_guests: boolean;
          confirmed_at: string;
          display_name: string;
          is_admin: boolean;
          person_id: string;
          role: Database["public"]["Enums"]["member_role"];
          user_id: string;
        }[];
      };
      transfer_ownership: { Args: { p_space: string; p_user: string }; Returns: undefined };
      tree_links: {
        Args: { p_space: string };
        Returns: {
          end_date: string;
          from_person_id: string;
          id: string;
          kind: Database["public"]["Enums"]["relationship_kind"];
          start_date: string;
          status: Database["public"]["Enums"]["edge_status"];
          subtype: Database["public"]["Enums"]["relationship_subtype"];
          to_person_id: string;
        }[];
      };
      tree_people: {
        Args: { p_space: string };
        Returns: {
          birth_date: string;
          birth_date_precision: Database["public"]["Enums"]["date_precision"];
          death_date: string;
          death_date_precision: Database["public"]["Enums"]["date_precision"];
          family_name: string;
          gender: Database["public"]["Enums"]["person_gender"];
          given_names: string;
          id: string;
          is_guardian: boolean;
          is_living: boolean;
          is_me: boolean;
          is_member: boolean;
        }[];
      };
      withdraw_proposal: { Args: { p_proposal: string }; Returns: undefined };
    };
    Enums: {
      admin_scope: "admin" | "guest_approval";
      consent_kind: "sensitive_family_data" | "cross_border_transfer";
      date_precision: "day" | "month" | "year" | "approximate";
      edge_status: "claimed" | "confirmed" | "disputed" | "rejected";
      invite_status: "pending" | "accepted" | "revoked" | "expired";
      member_role: "owner" | "member" | "guest";
      membership_status: "active" | "suspended" | "left" | "removed";
      person_gender: "female" | "male";
      proposal_kind:
        | "add_person"
        | "add_relationship"
        | "update_person"
        | "correct_relationship"
        | "erase_person"
        | "add_sibling";
      proposal_status: "pending" | "approved" | "rejected" | "withdrawn";
      relationship_kind: "parent_of" | "partner_of";
      relationship_subtype:
        | "biological"
        | "adoptive"
        | "step"
        | "foster"
        | "unknown"
        | "married"
        | "civil"
        | "customary"
        | "partner";
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">;

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">];

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R;
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R;
      }
      ? R
      : never
    : never;

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I;
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I;
      }
      ? I
      : never
    : never;

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U;
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U;
      }
      ? U
      : never
    : never;

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never;

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never;

export const Constants = {
  graphql_public: {
    Enums: {},
  },
  public: {
    Enums: {
      admin_scope: ["admin", "guest_approval"],
      consent_kind: ["sensitive_family_data", "cross_border_transfer"],
      date_precision: ["day", "month", "year", "approximate"],
      edge_status: ["claimed", "confirmed", "disputed", "rejected"],
      invite_status: ["pending", "accepted", "revoked", "expired"],
      member_role: ["owner", "member", "guest"],
      membership_status: ["active", "suspended", "left", "removed"],
      person_gender: ["female", "male"],
      proposal_kind: [
        "add_person",
        "add_relationship",
        "update_person",
        "correct_relationship",
        "erase_person",
        "add_sibling",
      ],
      proposal_status: ["pending", "approved", "rejected", "withdrawn"],
      relationship_kind: ["parent_of", "partner_of"],
      relationship_subtype: [
        "biological",
        "adoptive",
        "step",
        "foster",
        "unknown",
        "married",
        "civil",
        "customary",
        "partner",
      ],
    },
  },
} as const;
