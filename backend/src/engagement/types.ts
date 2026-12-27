export type EngagementCampusRule = {
  campusId: string;
  buildingIds?: string[];
};

export type EngagementAudience = {
  entireApp: boolean;
  campuses: EngagementCampusRule[];
};

export type EngagementCampaignStatus = 'scheduled' | 'processing' | 'sent' | 'failed' | 'cancelled';
