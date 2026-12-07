package service

import (
	"context"
	"reflect"
	"strings"
	"sync"
)

const avatarField = "avatar_url"

// SignAvatars signs the object key an account's avatar_url holds, in every
// field of v the response carries under that name. An absolute URL (a Google
// picture, an advertiser's already signed one) is left alone; a key that
// cannot be signed becomes null so the client shows initials.
func (s *Services) SignAvatars(ctx context.Context, v any) any {
	if v == nil || s == nil || s.Store == nil {
		return v
	}
	if !carriesAvatar(reflect.TypeOf(v), map[reflect.Type]bool{}) {
		return v
	}
	sign := s.mediaURL(ctx)
	out := reflect.New(reflect.TypeOf(v)).Elem()
	out.Set(reflect.ValueOf(v))
	signAvatarsIn(out, sign)
	return out.Interface()
}

var avatarTypes sync.Map // reflect.Type -> bool

// carriesAvatar reports whether a value of t can hold an avatar_url field.
func carriesAvatar(t reflect.Type, visiting map[reflect.Type]bool) bool {
	if known, ok := avatarTypes.Load(t); ok {
		return known.(bool)
	}
	if visiting[t] {
		return false
	}
	visiting[t] = true
	found := false
	switch t.Kind() {
	case reflect.Interface:
		found = true // only the value inside says
	case reflect.Pointer, reflect.Slice, reflect.Array:
		found = carriesAvatar(t.Elem(), visiting)
	case reflect.Map:
		found = carriesAvatar(t.Elem(), visiting)
	case reflect.Struct:
		for i := 0; i < t.NumField() && !found; i++ {
			f := t.Field(i)
			if !f.IsExported() {
				continue
			}
			found = isAvatarField(f) || carriesAvatar(f.Type, visiting)
		}
	}
	delete(visiting, t)
	if t.Kind() != reflect.Interface && (len(visiting) == 0 || found) {
		avatarTypes.Store(t, found)
	}
	return found
}

func isAvatarField(f reflect.StructField) bool {
	name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
	if name != avatarField {
		return false
	}
	t := f.Type
	if t.Kind() == reflect.Pointer {
		t = t.Elem()
	}
	return t.Kind() == reflect.String
}

// signAvatarsIn rewrites the avatar fields under v, which must be settable.
func signAvatarsIn(v reflect.Value, sign func(string) string) {
	switch v.Kind() {
	case reflect.Interface:
		if v.IsNil() {
			return
		}
		e := v.Elem()
		if !carriesAvatar(e.Type(), map[reflect.Type]bool{}) {
			return
		}
		c := reflect.New(e.Type()).Elem()
		c.Set(e)
		signAvatarsIn(c, sign)
		v.Set(c)
	case reflect.Pointer:
		if v.IsNil() || !carriesAvatar(v.Type(), map[reflect.Type]bool{}) {
			return
		}
		// A copy, so a value shared with other readers keeps its key.
		c := reflect.New(v.Type().Elem())
		c.Elem().Set(v.Elem())
		signAvatarsIn(c.Elem(), sign)
		v.Set(c)
	case reflect.Slice:
		if v.IsNil() || !carriesAvatar(v.Type(), map[reflect.Type]bool{}) {
			return
		}
		c := reflect.MakeSlice(v.Type(), v.Len(), v.Len())
		reflect.Copy(c, v)
		for i := 0; i < c.Len(); i++ {
			signAvatarsIn(c.Index(i), sign)
		}
		v.Set(c)
	case reflect.Array:
		for i := 0; i < v.Len(); i++ {
			signAvatarsIn(v.Index(i), sign)
		}
	case reflect.Map:
		if v.IsNil() || !carriesAvatar(v.Type(), map[reflect.Type]bool{}) {
			return
		}
		c := reflect.MakeMapWithSize(v.Type(), v.Len())
		for it := v.MapRange(); it.Next(); {
			e := reflect.New(v.Type().Elem()).Elem()
			e.Set(it.Value())
			signAvatarsIn(e, sign)
			c.SetMapIndex(it.Key(), e)
		}
		v.Set(c)
	case reflect.Struct:
		t := v.Type()
		for i := 0; i < t.NumField(); i++ {
			f := t.Field(i)
			if !f.IsExported() {
				continue
			}
			fv := v.Field(i)
			if isAvatarField(f) {
				signAvatarField(fv, sign)
			} else {
				signAvatarsIn(fv, sign)
			}
		}
	}
}

func signAvatarField(fv reflect.Value, sign func(string) string) {
	if fv.Kind() == reflect.Pointer {
		if fv.IsNil() || fv.Elem().String() == "" {
			return
		}
		signed := sign(fv.Elem().String())
		if signed == "" {
			fv.Set(reflect.Zero(fv.Type()))
			return
		}
		c := reflect.New(fv.Type().Elem())
		c.Elem().SetString(signed)
		fv.Set(c)
		return
	}
	if fv.String() != "" {
		fv.SetString(sign(fv.String()))
	}
}
