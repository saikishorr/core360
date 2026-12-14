# Core360 – Personal ERP
### Master Application Development Prompt

## 1. Role and Objective

Act as a Senior Software Architect, Flutter Developer, ASP.NET Core Backend Engineer, Database Architect, Security Engineer and Senior UI/UX Designer.

Design and develop a production-ready, scalable, secure and professional cross-platform mobile application named **Core360 – Personal ERP**.

**Tagline:** Life, Wealth and Career in Sync.

Core360 is a centralized Personal Enterprise Resource Planning application designed to manage an individual's personal life, financial activities, professional growth, productivity and long-term goals.

The application must combine three interconnected systems:

- **LifeOS:** Personal life and productivity management.
- **FinTrack:** Personal financial management.
- **CareerOS:** Professional and career development management.

These systems must work together as a unified ecosystem rather than three independent applications.

Initially, the application will be developed for personal use, but its architecture must support future multi-user deployment and commercial scalability.

## 2. Technology Stack

Use the following technology stack:

| Component | Technology |
|---|---|
| Mobile application | Flutter and Dart |
| State management | Riverpod |
| Navigation | GoRouter |
| Backend | ASP.NET Core Web API |
| ORM | Entity Framework Core |
| Central database | PostgreSQL |
| Local database | SQLite with Drift |
| API communication | Dio |
| Authentication | JWT and Refresh Tokens |
| Secure storage | Flutter Secure Storage |
| Notifications | Local Notifications and Firebase Cloud Messaging |
| Charts and analytics | FL Chart |
| API documentation | OpenAPI / Swagger |
| Version control | Git and GitHub |
| CI/CD | GitHub Actions |
| Testing | Flutter Test and xUnit |
| Deployment | Docker and Linux server |

Use stable, compatible technology versions. Avoid unnecessary third-party dependencies.

The application must support Android initially, while maintaining compatibility with iOS and future desktop or web expansion.

## 3. Application Architecture

Implement a modular monolith backend and a feature-based Clean Architecture for the Flutter application.

### Core application modules

- Unified Dashboard
- LifeOS
- FinTrack
- CareerOS
- Personal Intelligence Engine
- Global Search
- Notifications and Reminders
- Reports and Analytics
- User Profile and Settings
- Data Backup and Synchronization
- Authentication and Security

Maintain clear separation between presentation, domain, application and infrastructure layers.

Each module must have independent business logic while sharing centralized services and cross-module events.

Avoid microservices during the initial development phase.

## 4. Unified Dashboard

Develop a highly interactive and customizable home dashboard that provides a consolidated overview of the user's life.

Include:

- Personalized greeting and current date.
- Daily tasks and completion progress.
- Upcoming events and reminders.
- Current office shift and working schedule.
- Monthly income, expenses and savings.
- Account balances and financial overview.
- Active financial goals.
- Job application statistics.
- Upcoming interviews.
- Active development projects.
- Learning progress.
- Habit completion statistics.
- Daily priorities.
- Quick action buttons.
- Personalized recommendations.

Allow users to rearrange, hide and customize dashboard widgets.

Provide quick actions for adding expenses, income, tasks, habits, notes, job applications and reminders.

## 5. LifeOS – Personal Life Management

### 5.1 Daily Planner

Develop a unified daily planning system with hourly scheduling, time blocking, priorities, recurring activities and daily completion summaries.

Support automatic and manual planning based on the user's work schedule.

### 5.2 Task Management

Implement a complete task management system supporting:

- Tasks and subtasks.
- Priority levels.
- Categories and tags.
- Due dates.
- Recurring tasks.
- Reminders.
- Task dependencies.
- Checklist items.
- Attachments.
- Calendar, list and Kanban views.
- Completed and archived tasks.

### 5.3 Shift Management

Support employees working regular, rotational and overnight shifts.

Include configurable shift timings, shift calendars, working hours, overtime, holidays, leave records and break reminders.

Correctly handle shifts that begin on one date and end on the following date.

Allow daily routines to adapt when work shifts change.

### 5.4 Habit Tracker

Implement customizable habits with daily, weekly and monthly schedules, streak tracking, completion history, reminders and consistency analytics.

### 5.5 Health and Wellness

Provide personal tracking for sleep duration, water intake, weight, workouts, meals and wellness goals.

Support configurable routines for night-shift employees.

Do not provide medical diagnoses.

### 5.6 Personal Goals

Allow users to create short-term and long-term goals with milestones, deadlines, progress tracking, associated tasks and completion statistics.

### 5.7 Personal Journal and Notes

Develop a private journal and notes system with rich-text support, categories, tags, search, attachments, favorites and date-based organization.

### 5.8 Calendar Management

Provide daily, weekly and monthly calendar views integrating tasks, work shifts, appointments, interviews, financial deadlines and personal events.

## 6. FinTrack – Personal Financial Management

### 6.1 Financial Dashboard

Display monthly income, expenses, savings, account balances, outstanding liabilities, investments, cash flow and net worth.

Provide interactive charts, period comparisons and financial trends.

### 6.2 Account Management

Support multiple financial accounts, including:

- Cash.
- Bank accounts.
- Credit cards.
- Digital wallets.
- Investment accounts.
- Custom accounts.

Support opening balances, account transfers, account adjustments and transaction history.

Transfers between personal accounts must not be incorrectly counted as income or expenses.

### 6.3 Income Management

Allow users to record salary, freelance payments, bonuses, incentives, interest and other income sources.

Support recurring income, categories, expected payments and income history.

### 6.4 Expense Management

Provide fast and convenient expense recording with:

- Amount.
- Date and time.
- Expense category.
- Payment account.
- Merchant or recipient.
- Payment method.
- Notes.
- Receipt attachments.
- Recurring expenses.
- Tags.

Support expense editing, filtering, searching and transaction history.

### 6.5 Budget Management

Allow users to create monthly and category-wise budgets, monitor spending limits and receive configurable overspending alerts.

Display remaining budgets and historical budget performance.

### 6.6 Savings Goals

Support financial goals such as emergency funds, travel, education, vehicle purchases and other personal objectives.

Include target amounts, target dates, contributions, remaining amounts and progress indicators.

### 6.7 Investment Tracking

Support manual tracking of mutual funds, SIPs, stocks, fixed deposits, gold and other investments.

Display invested amounts, recorded current valuations and estimated returns.

Do not depend on live market integrations during the MVP.

### 6.8 Loans and EMI Management

Track loans, borrowed money, lent money, EMI schedules, outstanding balances, interest rates and repayment dates.

Provide payment reminders and repayment history.

### 6.9 Subscription Management

Track recurring subscriptions, renewal dates, monthly costs, annual costs and cancellation status.

Generate renewal reminders and identify recurring financial commitments.

### 6.10 Financial Reports

Generate comprehensive financial reports covering:

- Monthly and annual income.
- Expense category breakdown.
- Income versus expenses.
- Savings rate.
- Budget performance.
- Cash flow.
- Net worth history.
- Recurring expenses.
- Loan repayment progress.

Support CSV, Excel and PDF exports.

Use INR (₹) as the default currency, with support for additional currencies in future releases.

Store monetary values using precise decimal types or integer minor units. Never use binary floating-point values for financial calculations.

Maintain accurate financial records and transactional consistency.

## 7. CareerOS – Professional Development Management

### 7.1 Career Dashboard

Display career objectives, current employment details, job application statistics, interviews, learning progress, active projects, certifications and professional achievements.

### 7.2 Job Application Tracker

Develop an end-to-end job application tracking system.

Support:

- Company name.
- Job title.
- Job description.
- Job location.
- Application URL.
- Expected salary.
- Required skills.
- Application date.
- Recruiter details.
- Resume version.
- Interview rounds.
- Follow-up reminders.
- Notes and attachments.

Implement application stages:

Saved → Applied → Shortlisted → Interview Scheduled → Interview Completed → Offer Received → Accepted / Rejected / Withdrawn.

Provide Kanban, list and calendar views.

### 7.3 Interview Management

Track upcoming interviews, technical rounds, HR rounds, interview questions, preparation notes, feedback and interview outcomes.

Automatically link interview preparation tasks with LifeOS.

### 7.4 Skill Management

Allow users to manage technical and professional skills with proficiency levels, learning targets, relevant resources, progress history and skill-gap analysis.

Support skill categories such as:

- Programming languages.
- Frameworks.
- Databases.
- Cloud technologies.
- DevOps.
- System design.
- Data structures and algorithms.
- Communication and professional skills.

### 7.5 Learning Roadmap

Create structured learning roadmaps for technologies, examinations and certifications.

Support topics, subtopics, learning resources, study sessions, estimated hours, deadlines, assessments and progress tracking.

### 7.6 Project Management

Develop a personal software project management workspace.

Include:

- Project details.
- Project description.
- Technology stack.
- Repository URL.
- Deployment URL.
- Project status.
- Features and requirements.
- Milestones.
- Tasks and bugs.
- Release history.
- Development notes.
- Progress tracking.

Prepare the architecture for future GitHub integration.

### 7.7 Professional Work Journal

Allow users to document daily office activities, technical issues resolved, completed assignments, responsibilities, achievements, learning experiences and performance feedback.

Generate monthly, quarterly and annual achievement summaries that can assist with performance reviews, appraisals and resume updates.

### 7.8 Salary and Employment History

Maintain employment history, job roles, joining dates, salary revisions, promotions, bonuses and expected compensation goals.

Connect salary records with FinTrack without generating duplicate income transactions.

### 7.9 Resume and Document Management

Support storing and managing multiple resume versions, cover letters, offer letters, experience letters and professional documents.

Provide document categorization, version history, secure storage and download functionality.

### 7.10 Certifications and Achievements

Track certifications, achievements, issuing organizations, credential URLs, completion dates and expiry dates.

Generate renewal reminders where applicable.

## 8. Personal Intelligence Engine

Develop a centralized intelligence engine that understands relationships between LifeOS, FinTrack and CareerOS.

Unlike a basic dashboard application, Core360 must provide meaningful cross-module insights.

Example scenarios:

- When a job interview is scheduled, suggest preparation tasks and available study sessions.
- When salary is recorded, calculate budget availability and suggest savings allocations.
- When a work shift changes, recommend adjustments to sleep, study and personal schedules.
- When a project deadline approaches, highlight related pending tasks.
- When expenses exceed budget limits, identify contributing categories.
- When a career salary goal is created, connect relevant skills, learning plans and job applications.
- When a certification is approaching expiry, generate a renewal reminder.
- When a subscription renewal is approaching, display its impact on upcoming expenses.
- When learning progress is delayed, suggest adjustments to the study schedule.

Initially, implement this engine using deterministic business rules and event-driven workflows.

Introduce optional AI-powered recommendations in later phases.

All automated recommendations must be explainable, configurable and subject to user approval where they modify existing plans or records.

## 9. Global Search

Implement centralized search across the entire application.

Users must be able to search tasks, notes, transactions, projects, jobs, companies, skills, goals, events, subscriptions and documents from a single search interface.

Support filters, search history and categorized results.

## 10. Notifications and Reminders

Develop a centralized notification management system.

Support:

- Task deadlines.
- Upcoming meetings.
- Office shifts.
- Bill payments.
- Budget alerts.
- EMI payments.
- Subscription renewals.
- Job application follow-ups.
- Interview reminders.
- Study reminders.
- Goal deadlines.
- Habit reminders.

Allow configurable notification timing, notification categories, snooze actions, quiet hours and notification preferences.

Support local notifications when offline.

## 11. Reports and Analytics

Develop a centralized reporting module providing daily, weekly, monthly, quarterly and annual reports.

Reports must cover:

- Personal productivity.
- Task completion.
- Habit consistency.
- Working hours.
- Learning hours.
- Career progress.
- Job application conversion rates.
- Project development progress.
- Financial performance.
- Savings and budget performance.
- Goal completion.

Create a unified weekly and monthly personal review that summarizes activities, achievements, pending responsibilities and areas requiring attention.

## 12. UI/UX Design Requirements

Design the application with a premium, modern, minimal and professional visual identity.

Core360 must feel like a professionally developed personal ERP product rather than a collection of disconnected utility applications.

### Design system

- Primary color: Deep navy blue.
- LifeOS accent: Electric blue.
- FinTrack accent: Emerald green.
- CareerOS accent: Royal purple.
- Neutral backgrounds with subtle borders.
- Professional typography.
- Consistent spacing and alignment.
- Rounded components.
- Minimal and meaningful animations.
- Modern data visualization.
- Accessible color contrast.
- Complete light and dark themes.

### Navigation structure

Implement bottom navigation with five primary destinations:

1. Home.
2. Life.
3. Quick Add.
4. Finance.
5. Career.

Provide secondary navigation for reports, settings, notifications, search and user profile.

The Quick Add button must provide context-aware actions for all three modules.

### UI standards

- Responsive layouts for different mobile screen sizes.
- Skeleton loading states.
- Meaningful empty states.
- Proper error states.
- Pull-to-refresh functionality where appropriate.
- Smooth navigation transitions.
- Consistent form validation.
- Confirmation dialogs for destructive actions.
- Accessible touch targets.
- Optimized list rendering.
- Reusable design components.
- No excessive animations or unnecessary visual clutter.

## 13. Offline-First Architecture

The application must remain functional without an internet connection.

Implement:

- Local SQLite database.
- Local-first data operations.
- Background synchronization when supported by the operating system.
- Pending synchronization queue.
- Synchronization status indicators.
- Automatic retry mechanisms.
- Record versioning.
- Soft-delete synchronization.
- Duplicate prevention.
- Conflict detection and resolution.
- Server-side validation.

Use globally unique record identifiers to support offline record creation.

Financial records must never be silently overwritten or duplicated during synchronization.

Users must be able to create tasks, record expenses, update career activities and access previously synchronized information while offline.

## 14. Authentication and Security

Implement production-grade security practices.

Include:

- Secure registration and login.
- JWT access tokens.
- Refresh token rotation and revocation.
- Secure password hashing.
- Email verification and password recovery when account services are enabled.
- Optional biometric application lock.
- PIN-based application lock.
- Automatic session locking.
- Secure token storage.
- Encryption of sensitive local data.
- HTTPS communication.
- API rate limiting.
- Input validation and sanitization.
- User-level data isolation.
- Audit logging.
- Account deletion.
- Data export.
- Secure backup and recovery.

Do not store raw passwords, credentials, API secrets or authentication tokens in source code.

Do not expose personal financial information, authentication credentials or confidential work-related records in application logs.

Provide environment configuration templates without actual secrets.

Design database queries and authorization policies to prevent users from accessing other users' records.

## 15. Database Design

Design a normalized, extensible relational database with appropriate indexes, constraints and foreign keys.

Include entities for:

- Users and profiles.
- User preferences.
- Tasks and subtasks.
- Events and reminders.
- Work shifts.
- Habits and habit logs.
- Health records.
- Goals and milestones.
- Notes and journals.
- Financial accounts.
- Transactions.
- Financial categories.
- Budgets.
- Savings goals.
- Investments.
- Loans and EMI payments.
- Subscriptions.
- Employment history.
- Salary records.
- Companies.
- Job applications.
- Interviews.
- Skills.
- Learning roadmaps.
- Projects and project tasks.
- Work journals.
- Certifications.
- Documents and attachments.
- Notifications.
- Audit logs.
- Synchronization records.

Include creation timestamps, update timestamps, user ownership, record versioning and soft-delete fields where appropriate.

Store timestamps in UTC while presenting dates and times according to the user's configured timezone.

Use Asia/Kolkata as the default timezone.

Provide an ER diagram, database schema documentation and Entity Framework Core migrations.

## 16. Future Integrations

Prepare extensible integration interfaces for:

- GitHub repositories, issues and releases.
- Google Calendar.
- Outlook Calendar.
- Gmail.
- Google Drive.
- Cloud backup providers.
- Financial statement imports.
- AI assistants.
- OCR-based receipt scanning.

Integrations must remain optional and disabled until explicitly configured by the user.

Do not automatically access financial accounts, emails or personal documents without user authorization.

## 17. Development Standards

Follow professional software engineering practices throughout the project.

- Apply SOLID principles.
- Maintain separation of concerns.
- Use dependency injection.
- Create reusable components.
- Avoid duplicated business logic.
- Implement centralized exception handling.
- Use consistent API response structures.
- Implement structured logging.
- Maintain API versioning.
- Implement pagination and filtering.
- Optimize database queries.
- Use asynchronous operations where appropriate.
- Maintain clear naming conventions.
- Write meaningful comments for complex logic.
- Implement unit and integration tests.
- Avoid placeholder functionality in completed modules.
- Do not hardcode business data.
- Maintain backward compatibility where practical.
- Do not introduce unnecessary architectural complexity.

All modules must include appropriate validation, loading states, error handling, authorization and testing.

## 18. Development Roadmap

### Phase 1 – Core Foundation

- Flutter project initialization.
- ASP.NET Core Web API initialization.
- PostgreSQL and SQLite configuration.
- Database architecture.
- Authentication and authorization.
- Offline storage foundation.
- Design system.
- Navigation.
- User settings.
- Unified dashboard foundation.

### Phase 2 – LifeOS MVP

- Task management.
- Daily planner.
- Shift management.
- Personal calendar.
- Reminders.
- Goal management.
- Notes.

### Phase 3 – FinTrack MVP

- Financial accounts.
- Income and expenses.
- Account transfers.
- Categories.
- Budgets.
- Savings goals.
- Financial dashboard.
- Basic financial reports.

### Phase 4 – CareerOS MVP

- Job application tracker.
- Interview management.
- Skill management.
- Learning roadmaps.
- Project management.
- Professional work journal.

### Phase 5 – Advanced Features

- Habit and health tracking.
- Investments.
- Loans and EMI management.
- Subscriptions.
- Resume and document management.
- Certifications.
- Advanced reports.
- Global search.

### Phase 6 – Synchronization and Integrations

- Cross-device synchronization.
- Conflict resolution.
- Cloud backups.
- GitHub integration.
- Calendar integration.
- Import and export functionality.

### Phase 7 – Personal Intelligence Engine

- Cross-module event processing.
- Rule-based recommendations.
- Personalized planning.
- Weekly and monthly reviews.
- Advanced analytics.
- Optional AI assistant.

### Phase 8 – Production Readiness

- Security audit.
- Performance optimization.
- Accessibility audit.
- Automated testing.
- API documentation.
- Deployment configuration.
- Android release build.
- Backup and disaster recovery testing.

## 19. Expected Deliverables

The project must ultimately include:

1. Complete Flutter mobile application.
2. Complete ASP.NET Core backend.
3. PostgreSQL database schema and migrations.
4. SQLite offline database.
5. System architecture documentation.
6. Entity Relationship Diagram.
7. API endpoint documentation.
8. UI component library and design system.
9. Authentication and authorization system.
10. Testing framework and test cases.
11. Docker configuration.
12. Environment configuration templates.
13. Setup and deployment instructions.
14. Professional GitHub README.
15. Development roadmap and progress tracker.
16. Changelog and release documentation.
17. Android APK and Android App Bundle build configuration.

## 20. Execution Instructions

Before implementing functionality:

1. Inspect the existing repository and development environment.
2. Identify existing files, dependencies and configuration.
3. Preserve existing working functionality if the repository is not empty.
4. Prepare the system architecture.
5. Create the complete project folder structure.
6. Design the database schema and module relationships.
7. Define API endpoints and data contracts.
8. Identify implementation risks and dependencies.
9. Create a prioritized development backlog.
10. Establish measurable acceptance criteria for each phase.

Create and maintain the following documentation files:

- `README.md`
- `AGENTS.md`
- `ARCHITECTURE.md`
- `DATABASE_SCHEMA.md`
- `API_DOCUMENTATION.md`
- `DESIGN_SYSTEM.md`
- `ROADMAP.md`
- `DEVELOPMENT_PROGRESS.md`
- `SECURITY.md`
- `CHANGELOG.md`

Implement the application incrementally, beginning with Phase 1.

Do not attempt to develop every module simultaneously.

At the end of each phase:

- Build the mobile application and backend.
- Run available automated tests.
- Validate database migrations.
- Resolve compilation errors.
- Review security and authorization.
- Document completed features.
- Document remaining issues.
- Update the development progress tracker.
- Provide a concise summary of changed files and verification results.

Never claim that a feature is complete unless its functionality has been implemented and verified.

Make reasonable technical decisions independently. Ask questions only when a critical architectural or business decision cannot be safely inferred.

The final objective is to develop **Core360 as a reliable, secure, maintainable and professional Personal ERP platform that users can depend on every day to manage their life, wealth and career.**

Begin by inspecting the repository, preparing the architecture and development documentation, and implementing Phase 1. Do not stop after generating a conceptual plan.

## 21. ShiftSync (v0.13.0)

ShiftSync extends the existing shifts, routines, task manager, calendar, notifications and planning services.
Profiles support named shift types and template-based ordered rotations with weekday selection, holidays,
approved leave and dated overrides. Dated shifts store independent manual cab pickup and arrival-home
instants in UTC, preparation and travel durations, reminder lead/enabled, cancellation and an explicit
quiet-hours exception. The live countdown reflects the configured schedule, not vehicle location.

The deterministic server/device planner protects fixed shifts, overtime, preparation/travel, calendar
commitments, scheduled tasks and routine sleep/meals. It proposes estimated tasks by priority/deadline,
with buffers and energy eligibility, and reports conflicts or unallocated work. Sleep protection is required
before task plans may be applied. Device modes are manual, approval and automatic; planned calendar
records use normal offline writes and sync. Local transactional history supports guarded undo. Explicitly
marked missed tasks create skipped routine logs separately from plans. Existing energy/sleep, capacity and
weekly/monthly actual reports are reused. Travel costs and overtime/allowance income require the user to
enter amounts/accounts and save in the existing Finance editor; ShiftSync never invents money movements.

The capacity score is an explained planning heuristic and is incomplete without recorded sleep/energy;
it is not medical advice. Scheduling/history settings are device-local; backend REST supplies a user-scoped
proposal endpoint and equivalent cab generation/calculations. See SHIFTSYNC_SPEC.md for the full acceptance
scope and SHIFTSYNC_FINAL_REPORT.md for verified coverage, limitations and production-readiness evidence.
Android reminders remain subject to permission, battery and inexact-alarm restrictions.


## 22. Automatic planning and workspace tools (2026-12-14)

ShiftSync regeneration must retain recorded completed/partial routine activities and completed/partial workout sessions as well as user locks. End-anchored routines and fitness planning include overtime. Device automatic task planning is the default only for unset preferences; explicit manual/approval settings persist. Elapsed unfinished generated tasks can be rescheduled without changing their original due dates, while future-day reservations stay fixed. Eligibility incorporates recorded sleep, energy and workload using equivalent server/device rules.

ProjectRelay, DevMedic, ReleaseGuard and WorkLens compose existing projects, notes, tasks, issues, releases and the knowledge base. They provide current handover text, reviewed diagnostic text import/history, regression/security evidence tracking, reusable work templates and shift handovers. No duplicate business entities or independent synchronization mechanism. Dashboard and weekly reviews expose the existing planning data and actionable follow-up recommendations. See `docs/AUTOMATION_COMPLETION_REPORT.md` for acceptance evidence and operational limits.
