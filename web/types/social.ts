/**
 * The Go-getters — Domain Types for Social Feed & Content Architecture
 * Designed for seamless future backend (REST/GraphQL/Server Actions) integration.
 */

import type { RichTextDocumentV1 } from "@/lib/rich-text/document";

export type UserIntent =
  | "none"
  | "looking_for_cofounder"
  | "open_to_work"
  | "raising_funds"
  | "open_to_advisory";

export interface Author {
  id: string;
  name: string;
  handle: string;
  role: string;
  email?: string;
  avatarUrl?: string;
  verified: boolean;
  intent?: UserIntent;
  isFollowing?: boolean;
}

export type ContentTopic = 
  | "Dasturlash"
  | "Biznes & Startap"
  | "Dizayn & UX"
  | "Sun'iy intellekt"
  | "Ta'lim"
  | "Kitobxonlik"
  | "Umumiy"
  | (string & {});

export type ContentCategory = 
  | "all"
  | "discussion"
  | "analytical"
  | "experience";

export type PostType = "thought" | "project";
export type ContentKind = "article" | "video" | "news" | "thought";
export type ContentStatus = "draft" | "published" | "archived";
export type ProjectStage = "idea" | "mvp" | "launched" | "scaling";
export type ProjectLookingFor = "cofounder" | "feedback" | "investment" | "team";

export interface VideoChapterItem {
  time: string;
  seconds: number;
  title: string;
}

export interface Post {
  id: string;
  slug?: string | null;
  author: Author;
  title?: string;
  content: string;
  contentDoc?: RichTextDocumentV1 | null;
  postType?: PostType;
  contentKind?: ContentKind;
  status?: ContentStatus;
  isIndexable?: boolean;
  locale?: string;
  category?: ContentTopic;
  tags?: string[];
  coverImageUrl?: string | null;
  coverImageAlt?: string | null;
  seoTitle?: string | null;
  seoDescription?: string | null;
  focusKeyword?: string | null;
  canonicalUrl?: string | null;
  videoUrl?: string | null;
  youtubeVideoId?: string | null;
  bunnyVideoId?: string | null;
  videoDurationSeconds?: number | null;
  videoChapters?: VideoChapterItem[];
  transcript?: string | null;
  publishedAt?: string;
  projectUrl?: string;
  projectStage?: ProjectStage;
  lookingFor?: ProjectLookingFor;
  mediaUrls?: string[];
  topic?: ContentTopic;
  readingTimeMinutes?: number;
  createdAt: string;
  updatedAt?: string;
  likesCount: number;
  commentsCount: number;
  sharesCount: number;
  viewsCount?: number;
  isLiked?: boolean;
  isSaved?: boolean;
}

export interface Comment {
  id: string;
  postId: string;
  author: Author;
  content: string;
  createdAt: string;
  likesCount: number;
  isLiked?: boolean;
}

export interface CreatePostInput {
  title?: string;
  content: string;
  contentDoc?: RichTextDocumentV1 | null;
  postType?: PostType;
  projectUrl?: string;
  projectStage?: ProjectStage;
  lookingFor?: ProjectLookingFor;
  mediaUrls?: string[];
  topic?: ContentTopic;
  tags?: string[];
}

export interface UserProfile extends Author {
  bio: string;
  location?: string;
  joinedDate: string;
  website?: string;
  coverPhotoUrl?: string;
  socialLinks?: {
    github?: string;
    linkedin?: string;
    twitter?: string;
    website?: string;
  };
  isPrivate?: boolean;
  dmPermission?: "everyone" | "followed" | "nobody";
  showOnlineStatus?: boolean;
  twoFactorEnabled?: boolean;
  twoFactorType?: "authenticator" | "sms";
  theme?: "dark" | "light" | "system";
  primaryTopics?: ContentTopic[];
  stats: {
    postsCount: number;
    discussionsCount: number;
    repliesCount: number;
    totalDiscussionsEngaged: number;
    followersCount: number;
    followingCount: number;
  };
  isFollowing?: boolean;
  isSelf?: boolean;
  featuredPostId?: string;
}

export interface DiscussionReply {
  id: string;
  parentPostId: string;
  parentPostTitle: string;
  parentAuthorName: string;
  parentAuthorHandle: string;
  topic: ContentTopic;
  replyContent: string;
  createdAt: string;
  likesCount: number;
  isLiked?: boolean;
}

export type ProfileTab = "posts" | "discussions" | "replies";

export interface UserSession {
  phoneNumber: string;
  user: UserProfile;
  isAuthenticated: boolean;
  isOnboarded: boolean;
}

export interface OnboardingData {
  name: string;
  handle: string;
  role: string;
  bio: string;
  selectedTopics: string[];
  followedAuthorIds: string[];
}

export interface CommentThreadItem extends Comment {
  parentId?: string;
  replies?: CommentThreadItem[];
}

export type ReportTargetType = "post" | "comment" | "user" | "message" | "community_message";
export type ReportReasonType = 
  | "spam" 
  | "harassment" 
  | "misinformation" 
  | "inappropriate" 
  | "child_safety"
  | "other";

export interface ReportSubmission {
  targetId: string;
  targetType: ReportTargetType;
  targetSummary: string;
  reason: ReportReasonType;
  context?: string;
  createdAt: string;
}

export type SearchCategory = "all" | "user" | "post";

export interface SearchItem {
  id: string;
  type: "author" | "post" | "topic" | "user";
  title: string;
  subtitle?: string;
  snippet?: string;
  href: string;
  badge?: string;
  avatarUrl?: string;
  createdAt?: string;
  stats?: string;
}

export interface SearchResponse {
  items: SearchItem[];
  counts: {
    all: number;
    user: number;
    post: number;
  };
}
