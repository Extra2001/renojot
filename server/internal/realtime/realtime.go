package realtime

import (
	"encoding/json"
	"strings"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/subscriptions"
)

type realtimePayload struct {
	Action string         `json:"action"`
	Record map[string]any `json:"record"`
}

// RegisterHooks attaches strict server-side authorization guards to PocketBase realtime SSE
// and protected attachment file downloads.
func RegisterHooks(app core.App) {
	// Deletions include cascade deletes when an owner removes a project.
	app.OnRecordAfterDeleteSuccess("project_members").BindFunc(func(e *core.RecordEvent) error {
		RevokeUserSubscriptions(e.App, e.Record.GetString("user"), e.Record.GetString("project"))
		return e.Next()
	})

	// 1. SSE 事件分发前再次校验实时数据库成员关系，确保非成员与被移除成员绝不收到项目事件。
	app.OnRealtimeMessageSend().BindFunc(func(e *core.RealtimeMessageEvent) error {
		if e.Message == nil {
			return e.Next()
		}
		// 允许连接握手事件
		if e.Message.Name == "PB_CONNECT" {
			return e.Next()
		}

		rawAuth := e.Client.Get(apis.RealtimeClientAuthKey)
		authRec, _ := rawAuth.(*core.Record)
		if authRec == nil {
			return nil
		}
		if authRec.IsSuperuser() {
			return e.Next()
		}

		// A removed member may only receive an empty invalidation on their own topic.
		if strings.HasPrefix(e.Message.Name, "access_"+authRec.Id+"_") && string(e.Message.Data) == "{}" {
			return e.Next()
		}
		var payload realtimePayload
		if err := json.Unmarshal(e.Message.Data, &payload); err != nil || payload.Record == nil {
			// 非标准记录事件默认不向普通客户端放行
			return nil
		}

		colName, _ := payload.Record["collectionName"].(string)
		projectID := extractProjectID(colName, payload.Record)
		if projectID == "" {
			// 例如 users 集合仅允许本人
			if colName == "users" {
				recID, _ := payload.Record["id"].(string)
				if recID == authRec.Id {
					return e.Next()
				}
			}
			return nil
		}

		membership, err := authz.GetActiveMembership(e.App, projectID, authRec.Id)
		if err != nil || membership == nil {
			return nil
		}

		// 家庭私密业务集合：外部协作者与访客严禁收到任何事件
		if !membership.IsFamilyMember() {
			switch colName {
			case "projects", "items", "candidates", "quotes", "handoffs", "record_links", "transactions", "contracts", "changes":
				return nil
			case "records", "stages", "tasks", "inspections", "issues":
				vis, _ := payload.Record["visibility"].(string)
				if vis != "shared" {
					return nil
				}
			case "attachments":
				recRef, _ := payload.Record["record"].(string)
				if recRef == "" {
					return nil
				}
				parentRec, rErr := e.App.FindRecordById("records", recRef)
				if rErr != nil || parentRec.GetString("visibility") != "shared" {
					return nil
				}
			}
		}

		// 孤立附件仅上传者本人可见
		if colName == "attachments" {
			recRef, _ := payload.Record["record"].(string)
			createdBy, _ := payload.Record["createdBy"].(string)
			if recRef == "" && createdBy != authRec.Id {
				return nil
			}
		}

		return e.Next()
	})

	// 2. 受保护附件下载（含原图与缩略图）前再次校验实时项目成员资格与可见范围。
	// 即便被移除成员持有移除前换取的短时 file token，或工长拿到私密记录附件链接，均立即拒绝。
	app.OnFileDownloadRequest("attachments").BindFunc(func(e *core.FileDownloadRequestEvent) error {
		authRec := e.Auth
		if authRec == nil {
			token := strings.TrimSpace(e.Request.URL.Query().Get("token"))
			if token != "" {
				if rec, err := e.App.FindAuthRecordByToken(token, core.TokenTypeFile); err == nil {
					authRec = rec
				}
			}
		}
		if authRec == nil {
			return e.NotFoundError("文件不存在或无权访问", nil)
		}
		if authRec.IsSuperuser() {
			return e.Next()
		}
		if e.Record == nil {
			return e.NotFoundError("文件不存在或无权访问", nil)
		}

		projectID := e.Record.GetString("project")
		membership, err := authz.GetActiveMembership(e.App, projectID, authRec.Id)
		if err != nil || membership == nil {
			return e.NotFoundError("文件不存在或无权访问", nil)
		}

		recRef := e.Record.GetString("record")
		if recRef == "" && e.Record.GetString("createdBy") != authRec.Id {
			return e.NotFoundError("文件不存在或无权访问", nil)
		}
		if !membership.IsFamilyMember() {
			if recRef == "" {
				return e.NotFoundError("文件不存在或无权访问", nil)
			}
			parentRec, rErr := e.App.FindRecordById("records", recRef)
			if rErr != nil || parentRec.GetString("visibility") != "shared" {
				return e.NotFoundError("文件不存在或无权访问", nil)
			}
		}

		return e.Next()
	})
}

// RevokeUserSubscriptions removes project-targeted subscriptions for a removed user,
// and discards connections that only listen to revoked topics.
func RevokeUserSubscriptions(app core.App, userID string, projectID string) {
	if userID == "" {
		return
	}
	broker := app.SubscriptionsBroker()
	if broker == nil {
		return
	}
	for _, client := range broker.Clients() {
		rawAuth := client.Get(apis.RealtimeClientAuthKey)
		authRec, _ := rawAuth.(*core.Record)
		if authRec == nil || authRec.Id != userID {
			continue
		}
		topic := "access_" + userID + "_" + projectID
		if client.HasSubscription(topic) {
			go client.Send(subscriptions.Message{Name: topic, Data: []byte("{}")})
		}
		subs := client.Subscriptions()
		var toUnsub []string
		for sub := range subs {
			if sub != topic && (projectID == "" || strings.Contains(sub, projectID)) {
				toUnsub = append(toUnsub, sub)
			}
		}
		if len(toUnsub) > 0 {
			client.Unsubscribe(toUnsub...)
		}
	}
}

func extractProjectID(collectionName string, rec map[string]any) string {
	switch collectionName {
	case "projects":
		id, _ := rec["id"].(string)
		return id
	case "project_members", "records", "attachments", "items", "candidates", "quotes", "handoffs", "record_links", "transactions", "contracts", "changes", "stages", "tasks", "inspections", "issues":
		pid, _ := rec["project"].(string)
		return pid
	default:
		return ""
	}
}
